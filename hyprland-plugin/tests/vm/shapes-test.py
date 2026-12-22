# hyprland-plugin/tests/vm/shapes-test.py
# The first part of the test script of shapes-test.nix, which sets STRICT,
# SECTIONS, PLUGIN, SOURCE and NONCE above it, puts pix.py on the path and
# joins the parts (this one, a file a later section, main.py). It drives a
# Hyprland inside the test VM; `machine` is the NixOS test driver's.
# Here: the helpers every section uses (down to "boot"), then crit_shape's
# own sections. README.md has how a section is added.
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
    # the plugin's own ERR and CRIT lines in this instance's log, from line `since` on
    return [l[-260:] for l in hlog_since(since, r"ERR|CRIT") if "criticality-scram" in l or "crit_" in l]


def plugin_errs_all():
    # the same in the log of every Hyprland this run started
    out = machine.execute("cat /tmp/hypr/*/hyprland.log 2>/dev/null | grep -a -E 'ERR|CRIT' | grep -a -E 'criticality-scram|crit_' || true")[1]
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


def start_hypr(config="/etc/rig.lua", plugin=True):
    # config: /etc/rig.lua, or another of shapes-test.nix's (rig-stock.lua
    # is the same without the plugin: plugin=False then, its API is not
    # waited for)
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
    if plugin:
        # the plugin is loaded by the config; wait for its API
        for _ in range(40):
            if lua("assert(hl.plugin.shape.version() == 1)") == "ok":
                break
            time.sleep(0.25)
    time.sleep(1.5)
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
        "in_plugin": any("criticality-scram" in l for l in stack) if stack else None,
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


def frames_elsewhere():
    # frames that don't touch the shaped window: the other window there and back
    o = S.get("other")
    if not o or not client(o):
        return
    b = box_of(o)
    sel = lq(f"address:{o}")
    for i in range(3):
        dsp(f"hl.dsp.window.move({{ x = {b[0] + 1}, y = {b[1]}, window = {sel} }})")
        time.sleep(0.1)
        dsp(f"hl.dsp.window.move({{ x = {b[0]}, y = {b[1]}, window = {sel} }})")
        time.sleep(0.1)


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


(OUT / "crops").mkdir(exist_ok=True)


# ---------------------------------------------------------------- boot
machine.wait_for_unit("multi-user.target")
machine.wait_for_unit("ydotoold.service")
machine.succeed("mkdir -p /tmp/q && chmod 777 /tmp/q")
start_hypr()

S = {}  # shared state between sections


# ---------------------------------------------------------------- 0. the checks themselves
def sec_selftest():
    log("section 0: the pixel checks on synthetic pictures")
    (OUT / "selftest").mkdir(exist_ok=True)
    for name, ok, detail in pix_selftest.run(OUT / "selftest"):
        rec(f"0.selftest.{name}", ok, detail[:1500])


# ---------------------------------------------------------------- 1. load
def sec_load():
    out = alice("hyprctl plugin list")
    print(out)
    rec("1.plugin-list", "criticality-scram" in out, out.strip().replace("\n", " | ")[:300])
    # the documented way: the status as the error of an eval
    ev = alice("hyprctl eval 'error(hl.plugin.shape.status())'", check=False)[1]
    print(ev)
    rec("1.status-via-error", "crit_shape 1: enabled=1 draw=1 input=0" in ev and "hook out" in ev, ev.strip().replace("\n", " | ")[:400])
    st = status()
    S["status0"] = st
    rec("1.status-file", st.startswith("crit_shape 1: enabled=1 draw=1 input=0") and "pass-through: hook out, outlines: ok" in st, st.strip().replace("\n", " | "))
    errs = hlog_since(0, r"ERR|CRIT")
    errs = [l for l in errs if "from aquamarine" not in l]
    mine = [l for l in errs if "criticality-scram" in l or "crit_" in l]
    rec("1.no-ERR-in-log", len(mine) == 0, f"{len(mine)} plugin ERR/CRIT lines {mine[:5]}; others (not the plugin's): {len(errs) - len(mine)} e.g. {[l[:90] for l in errs if l not in mine][:3]}")
    crit = hlog_since(0, r"criticality-scram")
    print("\n".join(crit[:40]))
    ce = alice("hyprctl configerrors", check=False)[1]
    rec("1.no-config-errors", ce.strip() in ("", "no errors"), ce.strip()[:300])
    n = notes()
    rec("1.no-notifications", len(n) == 0, f"{n}")
    shot("10-load-empty")


# ---------------------------------------------------------------- 2. outlines
SHAPES = [
    ("cut", None),  # the rule's own: rect cut:14
    ("cross", "cross:60%,40% cut:12"),
    ("ellipse", "ellipse"),
    ("poly", "poly:50% 0,100% 100%,0 100%"),
    ("hole", "rect | hole:30%,30%,40%,40%"),
    ("round", "rect round:30"),
    ("rects", "rects:0,0,100%,48;0,48,240,-0 round:10"),
]


def outline_case(tag, addr, spec, scale, want, bw=3, extra=""):
    sel = f"address:{addr}"
    if spec is None:
        clearshape(sel)
    else:
        ok, err = setshape(sel, spec)
        if not ok:
            rec(f"2.{tag}.set", False, err)
            return None
    time.sleep(0.3)
    nudge(addr)
    g = get(sel)
    box = box_of(addr)
    if not g["contours"]:
        rec(f"2.{tag}.get", False, f"no outline: {g}")
        return None
    park()
    img = shot(f"20-{tag}")
    crop(img, f"20-{tag}", box, scale)
    r = pix.check_outline(img, g["contours"], box, scale, bw, want)
    nb = pix.check_no_rect_border(img, g["contours"], box, scale, bw)
    corners = pix.box_corner_classes(img, box, scale)
    detail = f"spec={g['spec']!r} box={box} thick={r['thick']} samples={r['n']} bad={r['bad']} firsts={r['firsts']} lasts={r['lasts']}"
    if r["bad"]:
        detail += f" e.g. {[(s['dev'], s['n'], s['first'], s['last'], s['prof']) for s in r['bad_samples'][:3]]}"
    rec(f"2.{tag}.border-on-outline", r["n"] > 0 and r["bad"] == 0, detail)
    rec(f"2.{tag}.no-rect-border", nb["bad"] == 0 and nb["checked"] > 0,
        f"checked={nb['checked']} (round the box {nb['box_points']}, beyond the band {nb['beyond_band']}) bad={nb['bad_points'][:4]} corners-inside={corners}{extra}")
    j = pix.check_joins(img, g["contours"], box, scale, bw, want)
    rec(f"2.{tag}.corners-and-joins", j["n"] > 0 and j["bad"] == 0,
        f"vertices={j['vertices']} {j['kinds']} judged px={j['n']} bad={j['bad']}" + (f" e.g. {j['bad_samples'][:3]}" if j["bad"] else ""))
    return {"img": img, "box": box, "contours": g["contours"], "r": r}


def sec_outlines():
    log("section 2: outlines")
    m = monitor()
    foot = spawn(FOOT, "foot")
    S["foot"] = foot
    place(foot, 100, 100, 400, 300)
    other = spawn(wev("wevO"), "wev")
    S["other"] = other
    place(other, 600, 120, 300, 200)
    st = status()
    print(st)
    rec("2.rule-from-criticality.lua", "\"rect cut:14\" from rule shaped" in st and "builtin_border=hidden" in st, st.strip().replace("\n", " | "))

    # foot focused (active colour); the other window shows Hyprland's own border
    for scale in (1.6, 1.0, 2.0):
        if abs(monitor()["scale"] - scale) > 1e-3:
            lua(f'hl.monitor({{ output = "", mode = "preferred", position = "auto", scale = "{scale}" }})')
            time.sleep(2.0)
            place(foot, 100, 100, 400, 300)
            place(other, 560, 120, 300, 200)
        got = monitor()["scale"]
        rec(f"2.scale-{scale}", abs(got - scale) < 1e-3, f"monitor scale {got}")
        focus(foot)
        for name, spec in SHAPES:
            res = outline_case(f"{name}@{scale}", foot, spec, scale, ("A",))
            if name == "cut" and res:
                # width against Hyprland's own border on the other (unshaped) window, inactive red
                hb = pix.hypr_border_thickness(res["img"], box_of(other), scale, ("I",))
                fb = [s for s in res["r"]["bad_samples"]]
                plugin_w = (res["r"]["lasts"], res["r"]["firsts"])
                h_top = (hb["top"][1] - hb["top"][0]) if hb["top"][0] is not None else None
                h_left = (hb["left"][1] - hb["left"][0]) if hb["left"][0] is not None else None
                ax = res["r"]["axis"]
                rec(f"2.cut@{scale}.width-equals-hyprland", h_top is not None and ax and all(a == (0, h_top) for a in ax),
                    f"plugin band on straight edges (first,last) {sorted(set(ax))}; all samples first={res['r']['firsts']} last={res['r']['lasts']} (round(3*{scale})={pix._rnd(3 * scale)}); Hyprland's border on the other window: top {hb['top'][:2]} {hb['top'][2]} left {hb['left'][:2]} {hb['left'][2]}")
        clearshape(f"address:{foot}")

    # back to scale 1.6 for the rest
    lua('hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "1.6" })')
    time.sleep(2.0)
    place(foot, 100, 100, 400, 300)
    place(other, 600, 120, 300, 200)
    scale = 1.6

    # focus: the other window focused -> foot's outline in the inactive colour, and back
    nudge(foot)
    focus(other)
    time.sleep(1.3)
    g = get(f"address:{foot}")
    img = shot("21-inactive")
    r = pix.check_outline(img, g["contours"], box_of(foot), scale, 3, ("I",))
    rec("2.focus.inactive-colour", r["n"] > 0 and r["bad"] == 0, f"samples={r['n']} bad={r['bad']} firsts={r['firsts']} lasts={r['lasts']}")
    # with animations off (the rig's config) there is no fade, as Hyprland's own border has none:
    # the first frames after the focus change are the active colour already
    b = box_of(foot)
    P = pix.to_dev(b, scale, b[0] + b[2] / 2, b[1])
    inac = pix.mean_rgb(img, P[0], P[1] - 2.5, 0)
    dsp(f'hl.dsp.focus({{ window = "address:{foot}" }})')
    time.sleep(0.15)
    machine.screenshot("21-jump")
    jump = pix.mean_rgb(Image.open(OUT / "21-jump.png").convert("RGB"), P[0], P[1] - 2.5, 0)
    rec("2.focus.no-fade-with-animations-off", pix.classify(inac) == "I" and pix.classify(jump) == "A", f"animations:enabled false: top-edge band before {inac}, right after the focus change {jump}")
    # the fade: three seconds (animations on, border animation speed 30, linear), so that a
    # screenshot lands well inside it on a slow machine too: a frame in the middle is neither colour.
    # "Neither" by distance from the two colours as measured at the same px, not by colour class.
    cfg("{ animations = { enabled = true } }")
    lua('hl.animation({ leaf = "border", enabled = true, speed = 30, bezier = "linear" })')
    still_i, still_a = inac, jump
    focus(other)
    time.sleep(3.4)
    inac = pix.mean_rgb(shot("21-inactive-again"), P[0], P[1] - 2.5, 0)
    focus(foot)
    time.sleep(0.25)
    machine.screenshot("21-fade-mid")
    mid = Image.open(OUT / "21-fade-mid.png").convert("RGB")
    time.sleep(3.4)
    img = shot("21-active-again")
    midc = pix.mean_rgb(mid, P[0], P[1] - 2.5, 0)
    endc = pix.mean_rgb(img, P[0], P[1] - 2.5, 0)
    apart = lambda p, q: max(abs(p[i] - q[i]) for i in range(3))
    rec("2.focus.fade", pix.classify(inac) == "I" and pix.classify(endc) == "A" and apart(midc, inac) >= 24 and apart(midc, endc) >= 24,
        f"top-edge band colour before {inac}, under a second into a 3 s fade {midc} ({apart(midc, inac):.0f} levels from the one, {apart(midc, endc):.0f} from the other; 24 asked), after {endc}")
    # and a fade ends on the colour itself, both ways: the same px as without a fade (the last
    # frame of a fade is the picture for its target, not one from a hair before it)
    rec("2.focus.fade-ends-on-the-colour", apart(inac, still_i) <= 1 and apart(endc, still_a) <= 1,
        f"top-edge band after a 3 s fade to inactive {inac} (without a fade {still_i}), to active {endc} (without a fade {still_a}); within 1 level asked")
    lua('hl.animation({ leaf = "border", enabled = true, speed = 10, bezier = "linear" })')
    cfg("{ animations = { enabled = false } }")

    # shadow: Hyprland's shadow on, the outline's shadow follows the shape
    cfg('{ decoration = { shadow = { enabled = true, range = 20, render_power = 3, color = "rgba(000000ff)" } } }')
    time.sleep(0.5)
    img = shot("22-shadow-on")
    crop(img, "22-shadow-on", box_of(foot), scale, pad=50)
    b = box_of(foot)
    P = pix.to_dev(b, scale, b[0] + b[2] / 2, b[1])
    on_top = pix.mean_rgb(img, P[0], P[1] - 5 - 4, 1)
    cc = pix.to_dev(b, scale, b[0], b[1])
    on_corner = pix.mean_rgb(img, cc[0] - 6, cc[1] - 6, 1)
    cfg("{ plugin = { crit_shape = { shadow = 0 } } }")
    time.sleep(0.5)
    img2 = shot("22-shadow-plugin-off")
    off_top = pix.mean_rgb(img2, P[0], P[1] - 5 - 4, 1)
    rec("2.shadow.on", on_top[0] < 115, f"4 px above the band, shadow on {on_top}; box's cut corner outside {on_corner}")
    rec("2.shadow.off", abs(off_top[0] - 128) <= 3, f"crit_shape shadow=0: {off_top}")
    cfg("{ plugin = { crit_shape = { shadow = 1 } } }")
    cfg("{ decoration = { shadow = { enabled = false } } }")
    time.sleep(0.4)

    # damage: move, resize and reshape; the old outline must leave nothing behind
    g0 = get(f"address:{foot}")
    b0 = box_of(foot)
    dsp(f'hl.dsp.window.move({{ x = 160, y = 180, window = "address:{foot}" }})')
    time.sleep(0.5)
    damage_check("move", foot, g0, b0, scale)
    g0, b0 = get(f"address:{foot}"), box_of(foot)
    dsp(f'hl.dsp.window.resize({{ x = 300, y = 200, window = "address:{foot}" }})')
    time.sleep(0.6)
    damage_check("resize", foot, g0, b0, scale)
    g0, b0 = get(f"address:{foot}"), box_of(foot)
    setshape(f"address:{foot}", "ellipse")
    time.sleep(0.5)
    damage_check("reshape", foot, g0, b0, scale)
    clearshape(f"address:{foot}")
    place(foot, 100, 100, 400, 300)

    # a shape change with nothing else touching the window: is it redrawn?
    nudge(foot)
    focus(foot)
    g0, b0 = get(f"address:{foot}"), box_of(foot)
    setshape(f"address:{foot}", "cross:60%,40% cut:12")
    time.sleep(0.3)
    g1 = get(f"address:{foot}")
    res = []
    for i in range(3):
        frames_elsewhere()
        park()
        im = shot(f"27-set-only-{i}")
        crop(im, f"27-set-only-{i}", b0, scale)
        r_new = pix.check_outline(im, g1["contours"], b0, scale, 3, ("A",))
        r_old = pix.check_outline(im, g0["contours"], b0, scale, 3, ("A",))
        res.append((r_new["n"] - r_new["bad"], r_new["n"], r_old["n"] - r_old["bad"], r_old["n"]))
    rec("2.damage.set-redraws", all(a == n and c < m for a, n, c, m in res), f"per frame (new outline ok/n, old outline still drawn ok/n): {res}")
    clearshape(f"address:{foot}")
    nudge(foot)

    # debug line
    setshape(f"address:{foot}", "rect cut:14 debug")
    nudge(foot)
    park()
    img = shot("23-debug")
    crop(img, "23-debug", box_of(foot), scale)
    g = get(f"address:{foot}")
    cnt = pix.count_classes(img, (100 * scale - 10, 100 * scale - 10, 500 * scale + 10, 400 * scale + 10))
    rec("2.debug-line", cnt.get("M", 0) > 200 and cnt.get("A", 0) < 50, f"magenta px {cnt.get('M', 0)}, green px {cnt.get('A', 0)}")
    clearshape(f"address:{foot}")

    dsp(f'hl.dsp.window.move({{ workspace = "4", follow = false, window = "address:{foot}" }})')
    time.sleep(0.4)
    # open and close with animations on (popin, 2 s, linear): frames during both
    lua('hl.animation({ leaf = "windowsIn", enabled = true, speed = 20, bezier = "linear", style = "popin 40%" })')
    lua('hl.animation({ leaf = "windowsOut", enabled = true, speed = 20, bezier = "linear", style = "popin 40%" })')
    lua('hl.animation({ leaf = "fadeIn", enabled = true, speed = 20, bezier = "linear" })')
    lua('hl.animation({ leaf = "fadeOut", enabled = true, speed = 20, bezier = "linear" })')
    cfg("{ animations = { enabled = true } }")
    if S.get("other") and client(S["other"]):
        place(S["other"], 950, 560, 200, 150)
    park()
    foot2, frames = open_frames("24-open", FOOT, "foot")
    S["foot2"] = foot2
    time.sleep(2.5)
    b2 = box_of(foot2)
    img = shot("24-open-done")
    crop(img, "24-open-done", b2, scale)
    g2 = get(f"address:{foot2}")
    r = pix.check_outline(img, g2["contours"], b2, scale, 3, ("A",))
    seen = summarize_frames(frames, b2, scale)
    edges = []
    for tt, nm in frames:
        im = Image.open(OUT / f"{nm}.png").convert("RGB")
        edges.append((tt, open_edge(im, b2, scale)))
    rec("2.open-animation-outline-every-frame", all(e[1] and e[1][1] for e in edges if e[1] is not None) and any(e[1] for e in edges), f"per frame (t, (window px bbox, greenish left edge, top edge)): {edges}")
    rec("2.open-animation", r["bad"] == 0 and r["n"] > 0, f"settled outline bad={r['bad']}/{r['n']} box={b2}; frames (t, foot px, border px): {seen}")
    # close through crit.close (SCRAM skipped for a shaped window): the outline goes with it
    machine.execute(f"su - alice -c 'export HYPRLAND_INSTANCE_SIGNATURE={SIG}; timeout 8 socat -u UNIX-CONNECT:/tmp/hypr/{SIG}/.socket2.sock - > /tmp/ev-close.log 2>&1 &' >/dev/null 2>&1")
    time.sleep(0.3)
    frames = close_frames("25-close", foot2, f'hl.plugin.scram.close("address:{foot2}")')
    time.sleep(2.5)
    img = shot("25-close-done")
    ob = box_of(S["other"]) if S.get("other") and client(S["other"]) else (0, 0, 0, 0)
    reg = (b2[0] * scale - 20, b2[1] * scale - 20, min((b2[0] + b2[2]) * scale + 20, (ob[0] - 4) * scale if ob[2] else 1e9), (b2[1] + b2[3]) * scale + 20)
    cnt = pix.count_classes(img, reg)
    seen = summarize_frames(frames, b2, scale)
    time.sleep(5)
    ev = machine.succeed("cat /tmp/ev-close.log || true")
    gone = client(foot2) is None
    rec("2.close-no-scram", gone and "scram>>" not in ev, f"closed={gone}; scram events: {[l for l in ev.splitlines() if 'scram' in l]}")
    rec("2.close-outline-follows", "NOTE", f"crit.close of the shaped foot, frames (t, foot px, border px): {seen}")
    rec("2.close-no-leftovers", cnt.get("A", 0) + cnt.get("I", 0) < 30, f"border-coloured px where it was, after: {cnt}")
    # the same close by Hyprland's own dispatcher, shaped; and a control with the shape off
    # controls: (option set before the close, shape) -> what the close looks like
    controls = (
        ("26-close-dsp-shaped", None, None),
        ("26-close-noscram-off", "{ plugin = { crit_scram = { enabled = 0 } } }", "off"),
        ("26-close-noscram-shaped", "{ plugin = { crit_scram = { enabled = 0 } } }", None),
        ("26-close-nodraw-shaped", "{ plugin = { crit_shape = { draw = 0 } } }", None),
        ("26-close-disabled-shaped", "{ plugin = { crit_shape = { enabled = 0 } } }", None),
        ("26-close-noscram-wev", "{ plugin = { crit_scram = { enabled = 0 } } }", "WEV"),
    )
    for tag, option, spec in controls:
        if spec == "WEV":
            f, _ = open_frames(tag + "-open", wev("wevC"), "wev", n=0)
            spec = None
        else:
            f, _ = open_frames(tag + "-open", FOOT, "foot", n=0)
        time.sleep(2.5)
        if spec:
            setshape(f"address:{f}", spec)
        if option:
            cfg(option)
        nudge(f)
        bf = box_of(f)
        frames = close_frames(tag, f, f'hl.dispatch(hl.dsp.window.close({{ window = "address:{f}" }}))')
        time.sleep(2.5)
        cfg("{ plugin = { crit_scram = { enabled = 1 }, crit_shape = { draw = 1, enabled = 1 } } }")
        rec(f"2.{tag}", "NOTE", f"frames (t, foot px, border px): {summarize_frames(frames, bf, scale)}")
    cfg("{ animations = { enabled = false } }")
    dsp(f'hl.dsp.window.move({{ workspace = "1", follow = false, window = "address:{foot}" }})')
    time.sleep(0.4)
    place(foot, 100, 100, 400, 300)


def open_frames(tag, cmd, cls, n=8):
    before = {c["address"] for c in clients()}
    dsp(f"hl.dsp.exec_cmd({lq(cmd)})")
    end = time.time() + 30
    addr = None
    while time.time() < end and not addr:
        st, out = alice("hyprctl -j clients", check=False)
        try:
            for c in json.loads(out):
                if c["address"] not in before and c["class"] == cls:
                    addr = c["address"]
        except Exception:
            pass
    t0 = time.time()
    frames = []
    for i in range(n):
        nm = f"{tag}-{i}"
        machine.screenshot(nm)
        frames.append((round(time.time() - t0, 2), nm))
    return addr, frames


def open_edge(im, b, scale):
    # the growing window's bounding box (anything not background inside the
    # final box), and whether its left and top edges are greener than grey
    X0, Y0 = int(b[0] * scale) - 10, int(b[1] * scale) - 10
    X1, Y1 = int((b[0] + b[2]) * scale) + 10, int((b[1] + b[3]) * scale) + 10
    p = im.load()
    xs, ys = [], []
    for y in range(Y0, Y1, 2):
        for x in range(X0, X1, 2):
            r, g, bb = p[x, y]
            if abs(r - 128) > 5 or abs(g - 128) > 5 or abs(bb - 128) > 5:
                xs.append(x)
                ys.append(y)
    if not xs:
        return None
    x0, y0, x1, y1 = min(xs), min(ys), max(xs), max(ys)
    my, mx = (y0 + y1) // 2, (x0 + x1) // 2
    left = max(range(x0 - 2, x0 + 6), key=lambda x: p[x, my][1] - p[x, my][0])
    top = max(range(y0 - 2, y0 + 6), key=lambda y: p[mx, y][1] - p[mx, y][0])
    gl = p[left, my][1] - p[left, my][0]
    gt = p[mx, top][1] - p[mx, top][0]
    return ((x0, y0, x1, y1), gl >= 8 and gt >= 8, (gl, gt))


def close_frames(tag, addr, code, n=6):
    lua(code)
    t0 = time.time()
    frames = []
    for i in range(n):
        nm = f"{tag}-{i}"
        machine.screenshot(nm)
        frames.append((round(time.time() - t0, 2), nm))
    return frames


def summarize_frames(frames, b, scale):
    seen = []
    for tt, nm in frames:
        im = Image.open(OUT / f"{nm}.png").convert("RGB")
        crop(im, nm, b, scale)
        c = pix.count_classes(im, (b[0] * scale - 20, b[1] * scale - 20, (b[0] + b[2]) * scale + 20, (b[1] + b[3]) * scale + 20))
        seen.append((tt, c.get("W", 0), c.get("A", 0) + c.get("I", 0)))
    return seen


def damage_check(tag, addr, g0, b0, scale):
    park()
    img = shot(f"26-damage-{tag}")
    g1, b1 = get(f"address:{addr}"), box_of(addr)
    crop(img, f"26-damage-{tag}", (min(b0[0], b1[0]), min(b0[1], b1[1]), max(b0[0] + b0[2], b1[0] + b1[2]) - min(b0[0], b1[0]), max(b0[1] + b0[3], b1[1] + b1[3]) - min(b0[1], b1[1])), scale)
    # where the old band was, far from the new one: no border colour
    bad, n = [], 0
    bw = 3
    for c in g0["contours"]:
        m = len(c)
        for i in range(m):
            x1, y1 = c[i]
            x2, y2 = c[(i + 1) % m]
            for t in (0.2, 0.4, 0.6, 0.8):
                qx, qy = x1 + (x2 - x1) * t, y1 + (y2 - y1) * t
                L = math.hypot(x2 - x1, y2 - y1) or 1
                nx, ny = (y2 - y1) / L, -(x2 - x1) / L
                if pix.point_in(g0["contours"], qx + nx * 0.4, qy + ny * 0.4):
                    nx, ny = -nx, -ny
                sx, sy = qx + nx * bw / 2, qy + ny * bw / 2
                if g1["contours"] and pix.outline_dist(g1["contours"], sx, sy) < bw + 3:
                    continue
                n += 1
                X, Y = pix.to_dev(b0, scale, sx, sy)
                c2 = pix.classify(pix.px(img, X, Y))
                if c2 in ("A", "I"):
                    bad.append(([round(sx, 1), round(sy, 1)], c2))
    r = pix.check_outline(img, g1["contours"], b1, scale, bw, ("A", "I"))
    rec(f"2.damage.{tag}", n > 0 and not bad and r["bad"] == 0, f"old-band samples={n} still border-coloured={bad[:6]}; new outline bad={r['bad']}/{r['n']}")


# ---------------------------------------------------------------- 2b. redraw
def old_band_left(img, g0_contours, keep_contours, b0, scale, bw=3):
    # samples on the old band (outside the old outline, half a border out)
    # far from every outline still meant to be drawn: border colour there is a trail
    bad, n = [], 0
    for c in g0_contours:
        m = len(c)
        for i in range(m):
            x1, y1 = c[i]
            x2, y2 = c[(i + 1) % m]
            for t in (0.2, 0.4, 0.6, 0.8):
                qx, qy = x1 + (x2 - x1) * t, y1 + (y2 - y1) * t
                L = math.hypot(x2 - x1, y2 - y1) or 1
                nx, ny = (y2 - y1) / L, -(x2 - x1) / L
                if pix.point_in(g0_contours, qx + nx * 0.4, qy + ny * 0.4):
                    nx, ny = -nx, -ny
                sx, sy = qx + nx * bw / 2, qy + ny * bw / 2
                if keep_contours and pix.outline_dist(keep_contours, sx, sy) < bw + 3:
                    continue
                n += 1
                X, Y = pix.to_dev(b0, scale, sx, sy)
                c2 = pix.classify(pix.px(img, X, Y))
                if c2 in ("A", "I"):
                    bad.append(([round(sx, 1), round(sy, 1)], c2))
    return n, bad


def rect_contour(b):
    x, y, w, h = b
    return [[(x, y), (x + w, y), (x + w, y + h), (x, y + h)]]


def sec_redraw():
    log("section 2b: redraw without anything else touching the window")
    scale = monitor()["scale"]
    if not S.get("foot") or not client(S["foot"]):
        S["foot"] = spawn(FOOT, "foot")
    if not S.get("other") or not client(S["other"]):
        S["other"] = spawn(wev("wevO"), "wev")
    foot = S["foot"]
    other = S["other"]
    place(other, 100, 480, 200, 150)
    place(foot, 100, 100, 400, 300)

    # R1: the first set() on a window that had no shape (no rule for wev)
    R = spawn(wev("wevR"), "wev")
    S["R"] = R
    place(R, 650, 420, 300, 250)
    focus(R)
    frames_elsewhere()
    park()
    b = box_of(R)
    im = shot("28-fresh-before")
    hb = pix.hypr_border_thickness(im, b, scale, ("A",))
    rec("2b.fresh.hyprland-border-before", hb["top"][0] is not None, f"Hyprland's own border on the unshaped wev: top {hb['top'][:2]} left {hb['left'][:2]}")
    ok, err = setshape(f"address:{R}", "ellipse")
    time.sleep(0.3)
    g1 = get(f"address:{R}")
    st = status()
    print(st)
    res = []
    for i in range(3):
        frames_elsewhere()
        park()
        im = shot(f"28-fresh-set-{i}")
        crop(im, f"28-fresh-set-{i}", b, scale)
        r = pix.check_outline(im, g1["contours"], b, scale, 3, ("A",))
        # set() without the rule keeps Hyprland's own border (README:
        # builtin_border=visible): samples where the ellipse runs along the
        # box edge merge with it and are left out
        X0, Y0 = pix.to_dev(b, scale, b[0], b[1])
        X1, Y1 = pix.to_dev(b, scale, b[0] + b[2], b[1] + b[3])
        lim = 2 * pix._rnd(3 * scale) + 3
        near = [q for q in r["bad_samples"] if min(abs(q["dev"][0] - X0), abs(q["dev"][0] - X1), abs(q["dev"][1] - Y0), abs(q["dev"][1] - Y1)) <= lim]
        far_bad = r["bad"] - len(near) if r["bad"] <= 64 else r["bad"]
        hb = pix.hypr_border_thickness(im, b, scale, ("A",))
        res.append((r["n"] - r["bad"], r["n"], far_bad, hb["left"][:2]))
    line = [l for l in st.splitlines() if R[2:] in l or R in l]
    rec("2b.fresh.set-draws-at-once", ok and all(n > 0 and fb == 0 for a, n, fb, _ in res) and "builtin_border=visible" in (line[0] if line else ""),
        f"set ok={ok} {err}; per frame (outline ok/n, bad away from the box edge, Hyprland's own left border band, kept as documented): {res}; status: {line[:1]}")

    # R2: clear() on it: the ellipse goes, Hyprland's border comes back, no nudge
    g0 = g1
    clearshape(f"address:{R}")
    time.sleep(0.3)
    res = []
    for i in range(3):
        frames_elsewhere()
        park()
        im = shot(f"28-fresh-clear-{i}")
        crop(im, f"28-fresh-clear-{i}", b, scale)
        n, bad = old_band_left(im, g0["contours"], rect_contour(b), b, scale)
        hb = pix.hypr_border_thickness(im, b, scale, ("A",))
        res.append((n, len(bad), hb["top"][:2]))
    rec("2b.fresh.clear-redraws", all(nb == 0 and n > 0 and ht[0] is not None for n, nb, ht in res),
        f"per frame (old ellipse samples, still border-coloured, Hyprland top border band): {res}")

    # R3: clear() of a set() shape on a ruled window: back to the rule's shape at once
    focus(foot)
    nudge(foot)
    setshape(f"address:{foot}", "ellipse")
    time.sleep(0.3)
    nudge(foot)
    g0, bf = get(f"address:{foot}"), box_of(foot)
    clearshape(f"address:{foot}")
    time.sleep(0.3)
    g1 = get(f"address:{foot}")
    res = []
    for i in range(3):
        frames_elsewhere()
        park()
        im = shot(f"28-rule-back-{i}")
        crop(im, f"28-rule-back-{i}", bf, scale)
        r = pix.check_outline(im, g1["contours"], bf, scale, 3, ("A",))
        n, bad = old_band_left(im, g0["contours"], g1["contours"], bf, scale)
        res.append((r["n"] - r["bad"], r["n"], n, len(bad)))
    rec("2b.clear-back-to-rule", g1["spec"] == "rect cut:14" and all(a == n and n > 0 and ob == 0 for a, n, _, ob in res),
        f"spec after clear {g1['spec']!r}; per frame (rule outline ok/n, old ellipse samples, still drawn): {res}")

    # R4: an option change that widens the decoration (shadow range 8 -> 40) shows in full
    cfg('{ decoration = { shadow = { enabled = true, range = 8, render_power = 1, color = "rgba(000000ff)" } } }')
    time.sleep(0.5)
    nudge(foot)
    park()
    P = pix.to_dev(bf, scale, bf[0] + bf[2] / 2, bf[1])
    Po = pix.to_dev(box_of(other), scale, box_of(other)[0] + box_of(other)[2] / 2, box_of(other)[1])
    d = pix._rnd(3 * scale) + round(24 * scale)
    im = shot("29-shadow-8")
    narrow = pix.mean_rgb(im, P[0], P[1] - d, 1)
    cfg('{ decoration = { shadow = { range = 40 } } }')
    time.sleep(0.3)
    res = []
    for i in range(2):
        frames_elsewhere()
        park()
        im = shot(f"29-shadow-40-{i}")
        crop(im, f"29-shadow-40-{i}", bf, scale, pad=80)
        res.append((pix.mean_rgb(im, P[0], P[1] - d, 1), pix.mean_rgb(im, Po[0], Po[1] - d, 1)))
    rec("2b.shadow-range-widens", abs(narrow[0] - 128) <= 3 and all(f[0] < 124 and abs(f[0] - o[0]) <= 12 for f, o in res),
        f"{d} device px above foot's band: range 8 {narrow}; range 40 per frame (foot shaped, wevO Hyprland's own shadow): {res}")
    cfg('{ decoration = { shadow = { enabled = false, range = 20, render_power = 3 } } }')
    time.sleep(0.4)

    # R5: an `input` shape whose region changes (input=0): the outline follows the commit
    qs = spawn("quickshell -p /etc/region/shell.qml > /tmp/qs-region.log 2>&1", "org.quickshell", title="Region")
    t_spawn = time.time()
    S["region"] = qs
    dsp(f'hl.dsp.window.move({{ x = 700, y = 40, window = "address:{qs}" }})')
    time.sleep(0.4)
    ok, err = setshape(f"address:{qs}", "input")
    time.sleep(0.4)
    focus(qs)
    frames_elsewhere()
    park()
    bq = box_of(qs)
    g0 = get(f"address:{qs}")
    im = shot("29-region-wide")
    crop(im, "29-region-wide", bq, scale, pad=30)
    r0 = pix.check_outline(im, g0["contours"], bq, scale, 3, ("A", "I"))
    st = status()
    line = [l for l in st.splitlines() if qs[2:] in l or qs in l]
    rec("2b.input-shape.wide", ok and r0["n"] > 0 and r0["bad"] == 0, f"set ok={ok} {err}; box={bq} pts={[len(c) for c in g0['contours']]} outline bad={r0['bad']}/{r0['n']}; status {line[:1]}; spawned {round(time.time() - t_spawn, 1)} s ago")
    while time.time() - t_spawn < 22:
        time.sleep(0.5)
    g1 = get(f"address:{qs}")
    if g1["contours"] == g0["contours"]:
        rec("2b.input-shape.follows-commit", "NOT TESTED", f"the region didn't change (Quickshell committed no new region?): {g1}; qs log {machine.execute('tail -5 /tmp/qs-region.log')[1]}")
    else:
        res = []
        for i in range(3):
            frames_elsewhere()
            park()
            im = shot(f"29-region-narrow-{i}")
            crop(im, f"29-region-narrow-{i}", bq, scale, pad=30)
            r = pix.check_outline(im, g1["contours"], bq, scale, 3, ("A", "I"))
            # Hyprland's own border stays round the box (set() without the rule)
            n, bad = old_band_left(im, g0["contours"], g1["contours"] + rect_contour(bq), bq, scale)
            res.append((r["n"] - r["bad"], r["n"], n, len(bad)))
        rec("2b.input-shape.follows-commit", all(a == n and n > 0 and ob == 0 for a, n, _, ob in res),
            f"input=0; per frame (new outline ok/n, old band samples, still drawn): {res}; old {g0['contours']} new {g1['contours']}")
    dsp(f'hl.dsp.window.close({{ window = "address:{qs}" }})')
    dsp(f'hl.dsp.window.close({{ window = "address:{R}" }})')
    time.sleep(1.0)
    place(other, 600, 120, 300, 200)
    place(foot, 100, 100, 400, 300)


# ---------------------------------------------------------------- 2f. fractional positions
# Boxes whose logical x, y, w or h land between device px. Hyprland rounds
# its own boxes to whole px; the plugin's band must take the same px.
FRAC_BOXES = {
    1.6: [(101, 103, 333, 211), (107, 109, 401, 297), (103, 101, 377, 263), (100, 100, 400, 300), (102, 104, 334, 212), (104, 106, 399, 301)],
    1.25: [(101, 103, 333, 211), (102, 102, 402, 298), (103, 106, 377, 263), (100, 100, 400, 300)],
    1.5: [(101, 103, 333, 211), (107, 109, 401, 297), (102, 104, 335, 213), (100, 100, 400, 300)],
}


def set_scale(scale):
    if abs(monitor()["scale"] - scale) > 1e-3:
        lua(f'hl.monitor({{ output = "", mode = "preferred", position = "auto", scale = "{scale}" }})')
        time.sleep(2.0)
    return monitor()["scale"]


def zoom(img, name, cx, cy, half=30, k=8):
    X0, Y0 = max(0, int(cx) - half), max(0, int(cy) - half)
    z = img.crop((X0, Y0, min(img.size[0], X0 + 2 * half), min(img.size[1], Y0 + 2 * half)))
    z = z.resize((z.size[0] * k, z.size[1] * k), Image.NEAREST)
    z.save(OUT / "crops" / f"{fname(name)}-x{k}.png")


def sec_frac():
    log("section 2f: fractional positions against Hyprland's own border")
    dsp('hl.dsp.focus({ workspace = "6" })')
    time.sleep(0.5)
    foot = spawn(FOOT, "foot")
    other = spawn(wev("wevF"), "wev")
    S["ffoot"], S["fother"] = foot, other
    sel = f"address:{foot}"
    # one border colour for both windows, focused or not: the plugin's band
    # and Hyprland's border are then compared value for value
    cfg('{ general = { col = { active_border = "rgb(00ff00)", inactive_border = "rgb(00ff00)" } } }')
    time.sleep(0.5)
    for scale in (1.6, 1.25, 1.5):
        got = set_scale(scale)
        rec(f"2f.scale-{scale}", abs(got - scale) < 1e-3, f"monitor scale {got}")
        t = pix._rnd(3 * scale)
        focus(foot)
        time.sleep(1.4)  # the border fade
        for bi, (x, y, w, h) in enumerate(FRAC_BOXES[scale]):
            place(foot, x, y, w, h)
            place(other, x + 560, y, w, h)
            bf, bo = box_of(foot), box_of(other)
            tag = f"{x},{y},{w},{h}@{scale}"
            if bf != (x, y, w, h) or bo != (x + 560, y, w, h):
                rec(f"2f.{tag}.boxes", False, f"the windows did not take the boxes: foot {bf} other {bo}")
                continue
            for sname, spec, corner in (("rect", "rect", None), ("cut", "rect cut:14", math.ceil(14 * scale) + t + 3)):
                ok, err = setshape(sel, spec)
                time.sleep(0.3)
                focus(foot)
                park()
                img = shot(f"60-frac-{sname}@{scale}-{bi}")
                r = pix.compare_borders(img, bf, bo, scale, 3, corner=corner)
                good = ok and pix.borders_equal(r)
                rec(f"2f.{sname}.{tag}.equals-hyprland-border", good,
                    f"device box plugin {r['dev_shaped']} Hyprland {r['dev_plain']} ({r['size'][0]}x{r['size'][1]}), band {r['thick']} px; ring px compared by exact RGB {r['n']} differing {r['diff']} {r['examples'][:4]}; "
                    f"band rows of exactly {r['band_colour']} above the top edge: plugin {r['band_rows'][0]} Hyprland {r['band_rows'][1]}; "
                    f"seam: first 2 rows/columns inside, {r['seam_n']} px, not exactly the window's own {r['content']}: {r['seam']} {r['seam_examples'][:3]}")
                if sname == "rect":
                    g = get(sel)
                    dv = pix.snapper(g["contours"], bf, scale)
                    j = pix.check_joins(img, g["contours"], bf, scale, 3, ("A",), tol=1.2, dev=dv)
                    rec(f"2f.rect.{tag}.corners", j["n"] > 0 and j["bad"] == 0, f"{j['kinds']} judged px={j['n']} bad={j['bad']} {j['bad_samples'][:2]}")
                if bi < 3 or scale != 1.6:
                    A = pix.hypr_box(bf, scale)
                    B = pix.hypr_box(bo, scale)
                    zoom(img, f"60-frac-{sname}@{scale}-{bi}-plugin-tl", A[0], A[1])
                    zoom(img, f"60-frac-{sname}@{scale}-{bi}-plugin-br", A[2], A[3])
                    zoom(img, f"60-frac-{sname}@{scale}-{bi}-hyprland-tl", B[0], B[1])
                    zoom(img, f"60-frac-{sname}@{scale}-{bi}-hyprland-br", B[2], B[3])
        clearshape(sel)

    # every shape of the matrix at a fractional box, at scale 1.6:
    # straight edges crisp and on whole px, cuts and curves on the outline
    scale = set_scale(1.6)
    t = pix._rnd(3 * scale)
    for bi, (x, y, w, h) in enumerate(((107, 109, 401, 297), (101, 103, 333, 211))):
        place(foot, x, y, w, h)
        place(other, x + 560, y, w, h)
        bf = box_of(foot)
        focus(foot)
        for name, spec in SHAPES:
            if spec is None:
                clearshape(sel)
            else:
                setshape(sel, spec)
            time.sleep(0.3)
            park()
            img = shot(f"61-fracshape-{name}-{bi}")
            g = get(sel)
            if not g["contours"]:
                rec(f"2f.{name}.{bi}.get", False, f"{g}")
                continue
            dv = pix.snapper(g["contours"], bf, scale)
            r = pix.check_outline(img, g["contours"], bf, scale, 3, ("A",), dev=dv)
            crisp = [a for a in r["axis"] if a != (0, t)]
            j = pix.check_joins(img, g["contours"], bf, scale, 3, ("A",), tol=1.2, dev=dv)
            rec(f"2f.{name}.box{bi}.border-on-outline", r["n"] > 0 and r["bad"] == 0, f"box={bf} samples={r['n']} bad={r['bad']} firsts={r['firsts']} lasts={r['lasts']} {[(q['dev'], q['first'], q['last'], q['prof']) for q in r['bad_samples'][:2]]}")
            rec(f"2f.{name}.box{bi}.straight-edges-whole-px", not crisp, f"axis-aligned edge samples {len(r['axis'])}, band (first,last) other than (0,{t}): {crisp[:6]}")
            rec(f"2f.{name}.box{bi}.corners-and-joins", j["n"] > 0 and j["bad"] == 0, f"vertices={j['vertices']} {j['kinds']} judged px={j['n']} bad={j['bad']} {j['bad_samples'][:2]}")
            if bi == 0:
                crop(img, f"61-fracshape-{name}", bf, scale)
                A = pix.hypr_box(bf, scale)
                zoom(img, f"61-fracshape-{name}-tl", A[0] + 20, A[1] + 20, half=40)
                if name == "cross":
                    # the concave corner of the cross's top left notch, and a cut
                    c0 = dv(bf[0] + bf[2] * 0.2, bf[1] + bf[3] * 0.3)
                    zoom(img, "61-fracshape-cross-concave", c0[0], c0[1], half=40)
                if name == "rects":
                    c0 = dv(bf[0] + 240, bf[1] + 48)
                    zoom(img, "61-fracshape-rects-concave", c0[0], c0[1], half=40)
        clearshape(sel)
    cfg('{ general = { col = { active_border = "rgb(00ff00)", inactive_border = "rgb(ff0000)" } } }')
    time.sleep(0.3)


# ---------------------------------------------------------------- 2c. curves
def sec_curves():
    log("section 2c: curves at size")
    scale = set_scale(1.6)
    dsp('hl.dsp.focus({ workspace = "6" })')
    time.sleep(0.5)
    foot = S.get("ffoot")
    if not foot or not client(foot):
        foot = spawn(FOOT, "foot")
        S["ffoot"] = foot
    other = S.get("fother")
    if not other or not client(other):
        other = spawn(wev("wevF"), "wev")
        S["fother"] = other
    sel = f"address:{foot}"
    for tag, (x, y, w, h) in (("400x300", (100, 100, 400, 300)), ("big", (40, 30, 1100, 680)), ("big-frac", (41, 33, 1099, 677))):
        # the other window underneath, the same box: what the pointer reaches through the corners
        place(other, x, y, w, h)
        place(foot, x, y, w, h)
        ok, err = setshape(sel, "ellipse")
        time.sleep(0.4)
        focus(foot)
        time.sleep(1.2 if tag == "400x300" else 0.3)
        park()
        img = shot(f"62-ellipse-{tag}", settle=0.8)
        bf = box_of(foot)
        g = get(sel)
        npts = len(g["contours"][0]) if g["contours"] else 0
        A = pix.hypr_box(bf, scale)
        rx, ry = (A[2] - A[0]) / 2, (A[3] - A[1]) / 2
        need = math.ceil(2 * math.pi / (2 * math.acos(1 - 0.25 / max(rx, ry))))
        rec(f"2c.ellipse-{tag}.segments", ok and 32 < npts <= 256 and npts >= need, f"box={bf} device radii {rx}x{ry}: {npts} segments (a quarter px of flatness takes {need}; a fixed 32 is a visible polygon at this size)")
        r = pix.check_ellipse_band(img, bf, scale, 3, ("A",))
        rec(f"2c.ellipse-{tag}.band-on-the-true-ellipse", r["bad"] == 0, f"{r['n']} points round the true curve: bad={r['bad']} firsts={r['firsts']} lasts={r['lasts']} {r['bad_samples'][:3]}")
        dv = pix.snapper(g["contours"], bf, scale)
        j = pix.check_joins(img, g["contours"], bf, scale, 3, ("A",), dev=dv)
        rec(f"2c.ellipse-{tag}.every-vertex", j["n"] > 0 and j["bad"] == 0, f"vertices={j['vertices']} judged px={j['n']} bad={j['bad']} {j['bad_samples'][:2]}")
        crop(img, f"62-ellipse-{tag}", bf, scale)
        cx, cy = (A[0] + A[2]) / 2, (A[1] + A[3]) / 2
        for deg in (0, 6, 45, 90, 174):
            a = math.radians(deg)
            zoom(img, f"62-ellipse-{tag}-{deg}deg", cx + rx * math.cos(a), cy - ry * math.sin(a), half=40)

        if tag == "big":
            # the pointer follows the same curve: 2.5 px inside the true
            # ellipse is the window's, 2.5 px outside goes through to the
            # window underneath. Angles in the middle of a 32-gon's sides,
            # where its straight side ran 2.6 px inside the curve here.
            cfg("{ plugin = { crit_shape = { input = 1 } } }")
            time.sleep(0.3)
            lcx, lcy, lrx, lry = bf[0] + bf[2] / 2, bf[1] + bf[3] / 2, bf[2] / 2, bf[3] / 2
            res = []
            for kq in (1, 3, 6, 11, 18, 27):
                a = 2 * math.pi * (kq + 0.5) / 32
                ex, ey = lrx * math.cos(a), lry * math.sin(a)
                nx, ny = ex / (lrx * lrx), ey / (lry * lry)
                L = math.hypot(nx, ny)
                nx, ny = nx / L, ny / L
                cursor(lcx, lcy)
                cursor(round(lcx + ex - nx * 2.5, 2), round(lcy + ey - ny * 2.5, 2))
                a_in = active()
                cursor(round(lcx + ex + nx * 2.5, 2), round(lcy + ey + ny * 2.5, 2))
                a_out = active()
                res.append((kq, a_in == foot, a_out == other))
            rec("2c.ellipse-big.pointer-follows-the-curve", all(i and o for _, i, o in res), f"(32-gon side, 2.5 px inside is the ellipse's, 2.5 px outside reaches the window under it): {res}")
            cfg("{ plugin = { crit_shape = { input = 0 } } }")
            focus(foot)
            time.sleep(1.3)

    # round corners at size
    place(foot, 40, 30, 1100, 680)
    for tag, spec in (("round120", "rect round:120"), ("round30-big", "rect round:30"), ("L-round", "rects:0,0,100%,200;0,200,500,-0 round:60/40")):
        ok, err = setshape(sel, spec)
        time.sleep(0.4)
        park()
        img = shot(f"63-{tag}", settle=0.8)
        bf = box_of(foot)
        g = get(sel)
        dv = pix.snapper(g["contours"], bf, scale)
        r = pix.check_outline(img, g["contours"], bf, scale, 3, ("A",), dev=dv, min_len_dev=4.0)
        j = pix.check_joins(img, g["contours"], bf, scale, 3, ("A",), dev=dv)
        npts = sum(len(c) for c in g["contours"])
        rec(f"2c.{tag}.outline", ok and r["n"] > 0 and r["bad"] == 0 and j["bad"] == 0 and j["n"] > 0,
            f"{npts} segments; edges samples={r['n']} bad={r['bad']} firsts={r['firsts']} lasts={r['lasts']}; vertices={j['vertices']} {j['kinds']} judged px={j['n']} bad={j['bad']} {j['bad_samples'][:2]} {[(q['dev'], q['first'], q['last'], q['prof']) for q in r['bad_samples'][:2]]}")
        if tag == "round120":
            # the arc against the true circle: radius 120 logical round (120,120) of the box
            A = pix.hypr_box(bf, scale)
            R = 120 * scale
            bad = []
            for deg in range(93, 178, 6):
                a = math.radians(deg)
                P = (A[0] + R + R * math.cos(a), A[1] + R - R * math.sin(a))
                first, last, prof = pix.band(img, P, (math.cos(a), -math.sin(a)), ("A",))
                if first is None or abs(first) > 1.6 or abs(last - pix._rnd(3 * scale)) > 1.6:
                    bad.append((deg, first, last, prof))
            rec("2c.round120.arc-on-the-true-circle", not bad, f"15 points on the top left arc, radius {R} device px: bad {bad[:4]}")
        A = pix.hypr_box(bf, scale)
        crop(img, f"63-{tag}", bf, scale)
        zoom(img, f"63-{tag}-tl", A[0] + 30, A[1] + 30, half=45)
        if tag == "L-round":
            c0 = dv(bf[0] + 500, bf[1] + 200)
            zoom(img, "63-L-round-concave", c0[0] + 20, c0[1] + 20, half=45)
    clearshape(sel)
    place(foot, 100, 100, 400, 300)
    place(other, 660, 100, 400, 300)
    dsp('hl.dsp.focus({ workspace = "1" })')
    time.sleep(0.5)


# ---------------------------------------------------------------- 2p. round: at any angle
# (tag, spec, the polygon as fractions of the box, round: convex, concave)
POLYS = [
    ("tri-round30", "poly:50% 0,100% 100%,0 100% round:30", [(0.5, 0), (1, 1), (0, 1)], 30, 0),
    ("hex-round20", "poly:25% 0,75% 0,100% 50%,75% 100%,25% 100%,0 50% round:20", [(0.25, 0), (0.75, 0), (1, 0.5), (0.75, 1), (0.25, 1), (0, 0.5)], 20, 0),
    ("arrow-round16", "poly:0 30%,60% 30%,60% 0,100% 50%,60% 100%,60% 70%,0 70% round:16/16", [(0, 0.3), (0.6, 0.3), (0.6, 0), (1, 0.5), (0.6, 1), (0.6, 0.7), (0, 0.7)], 16, 16),
]


def true_outline(corners, n=64):
    # the rounded polygon as a fine polyline: every arc in n steps
    pts = []
    for c in corners:
        if c["rho"] <= 0:
            pts.append(c["v"])
            continue
        pts.append(c["p1"])
        pts.extend(P for P, _ in pix.arc_points(c, n))
        pts.append(c["p2"])
    return [pts]


def sec_polyround():
    log("section 2p: round: on corners that are not right angles")
    scale = set_scale(1.6)
    t = pix._rnd(3 * scale)
    dsp('hl.dsp.focus({ workspace = "6" })')
    time.sleep(0.5)
    foot = S.get("ffoot")
    if not foot or not client(foot):
        foot = spawn(FOOT, "foot")
        S["ffoot"] = foot
    other = S.get("fother")
    if not other or not client(other):
        other = spawn(wev("wevF"), "wev")
        S["fother"] = other
    sel = f"address:{foot}"
    first = True
    for tag, spec, frac, rc, rv in POLYS:
        for bi, (x, y, w, h) in enumerate(((100, 100, 400, 300), (101, 103, 333, 211))):
            # the other window underneath, the same box: what the pointer reaches outside the shape
            place(other, x, y, w, h)
            place(foot, x, y, w, h)
            ok, err = setshape(sel, spec)
            time.sleep(0.4)
            focus(foot)
            time.sleep(1.2 if first else 0.3)
            first = False
            park()
            img = shot(f"64-{tag}-{bi}", settle=0.6)
            bf = box_of(foot)
            g = get(sel)
            if not ok or not g["contours"]:
                rec(f"2p.{tag}.box{bi}.set", False, f"{err} {g}")
                continue
            pts = [p for c in g["contours"] for p in c]
            lo = (min(p[0] for p in pts), min(p[1] for p in pts))
            hi = (max(p[0] for p in pts), max(p[1] for p in pts))
            inside = lo[0] >= bf[0] - 0.01 and lo[1] >= bf[1] - 0.01 and hi[0] <= bf[0] + bf[2] + 0.01 and hi[1] <= bf[1] + bf[3] + 0.01
            rec(f"2p.{tag}.box{bi}.inside-the-window", inside, f"box={bf}; the outline's bounds {lo} .. {hi} ({len(pts)} points)")

            # get() against the true arcs: a circle of the radius asked for in every corner, touching both edges
            poly = [(bf[0] + fx * bf[2], bf[1] + fy * bf[3]) for fx, fy in frac]
            corners = pix.round_corners(poly, rc, rv)
            truth = true_outline(corners)
            off_truth = max(pix.outline_dist(truth, px_, py_) for (px_, py_) in pts)
            off_plugin = max(pix.outline_dist(g["contours"], px_, py_) for (px_, py_) in truth[0])
            flat = 0.25 / scale
            radii = sorted({round(c["rho"], 3) for c in corners})
            short = [(ci, round(c["rho"], 2)) for ci, c in enumerate(corners) if c["rho"] > 0 and not c["fits"]]
            rec(f"2p.{tag}.box{bi}.outline-is-the-true-arcs", off_truth <= 0.02 and off_plugin <= flat + 0.02 and (bi != 0 or not short),
                f"corners {len(corners)}, arc radii {radii} (asked {rc}/{rv}; corners with too little edge for it, given the largest that fits: {short}); the plugin's points are at most {off_truth:.4f} px off the true outline, the true arcs at most {off_plugin:.4f} px off the plugin's segments (flatness {flat:.4f})")

            # the picture: the band along the true arcs, and along the plugin's own outline
            dv = pix.snapper(g["contours"], bf, scale)
            bad, n_arc = [], 0
            for ci, c in enumerate(corners):
                if c["rho"] <= 0:
                    continue
                for (P, n) in pix.arc_points(c, 5):
                    n_arc += 1
                    f1, l1, prof = pix.band(img, dv(*P), n, ("A",))
                    if f1 is None or abs(f1) > 1.6 or abs(l1 - t) > 1.6:
                        bad.append((ci, [round(v, 1) for v in dv(*P)], f1, l1, prof))
            rec(f"2p.{tag}.box{bi}.band-on-the-true-arcs", n_arc > 0 and not bad, f"{n_arc} points on the arcs: band starts on the arc and is {t} px wide; bad {bad[:4]}")
            r = pix.check_outline(img, g["contours"], bf, scale, 3, ("A",), dev=dv, min_len_dev=4.0)
            j = pix.check_joins(img, g["contours"], bf, scale, 3, ("A",), dev=dv)
            rec(f"2p.{tag}.box{bi}.outline", r["n"] > 0 and r["bad"] == 0 and j["n"] > 0 and j["bad"] == 0,
                f"edges samples={r['n']} bad={r['bad']} firsts={r['firsts']} lasts={r['lasts']}; vertices={j['vertices']} {j['kinds']} judged px={j['n']} bad={j['bad']} {j['bad_samples'][:2]} {[(q['dev'], q['first'], q['last'], q['prof']) for q in r['bad_samples'][:2]]}")
            if bi == 0:
                crop(img, f"64-{tag}", bf, scale)
                for ci, c in enumerate(corners):
                    if c["rho"] > 0 and (ci < 3 or tag != "arrow-round16" or not c["convex"]):
                        m = dv(*pix.arc_points(c, 1)[0][0])
                        zoom(img, f"64-{tag}-corner{ci}", m[0], m[1], half=40)

            if bi != 0:
                continue
            # the pointer changes hands along the arcs: 2.5 px inside the
            # arc's middle is the window's, outside it (towards the tip the
            # corner had, or into the notch) goes through to the window
            # underneath; so does the tip itself, which is not the window's
            # any more (a concave corner's tip, filled in, is)
            cfg("{ plugin = { crit_shape = { input = 1 } } }")
            time.sleep(0.3)
            lcx, lcy = bf[0] + bf[2] / 2, bf[1] + bf[3] / 2
            res, good = [], True
            for ci, c in enumerate(corners):
                if c["rho"] <= 0:
                    continue
                (M, n) = pix.arc_points(c, 1)[0]
                out_d = min(2.5, c["gap"] - 1.0) if c["convex"] else 2.5
                cursor(lcx, lcy)
                cursor(round(M[0] - n[0] * 2.5, 2), round(M[1] - n[1] * 2.5, 2))
                a_in = active()
                cursor(round(M[0] + n[0] * out_d, 2), round(M[1] + n[1] * out_d, 2))
                a_out = active()
                tip_d = min(3.0, c["gap"] / 2)
                cursor(round(c["v"][0] + c["bis"][0] * tip_d, 2), round(c["v"][1] + c["bis"][1] * tip_d, 2))
                a_tip = active()
                tip_ok = (a_tip == other) if c["convex"] else (a_tip == foot)
                if c["convex"] and c["gap"] < 2.4:
                    tip_ok = True  # too near the arc to tell
                res.append((ci, "convex" if c["convex"] else "concave", round(c["gap"], 1), a_in == foot, a_out == other, tip_ok))
                good = good and a_in == foot and a_out == other and tip_ok
            rec(f"2p.{tag}.pointer-follows-the-arcs", good and len(res) > 0, f"(corner, kind, px from tip to arc, inside the arc is the window's, outside reaches the window under it, the old tip is on the right side): {res}")
            cfg("{ plugin = { crit_shape = { input = 0 } } }")
            focus(foot)
    clearshape(sel)
    place(foot, 100, 100, 400, 300)
    place(other, 660, 100, 400, 300)
    dsp('hl.dsp.focus({ workspace = "1" })')
    time.sleep(0.5)


# ---------------------------------------------------------------- 2s. shadows, border_size 0, too large
BG = (128, 128, 128)


def shadow_cfg(rng, off, enabled=True, power=1, color="rgba(000000ff)", inactive=None):
    # a colour as "rgba(..)", or a gradient as its Lua table; color_inactive the same unless given
    q = lambda c: c if c.startswith("{") else f'"{c}"'
    cfg(f'{{ decoration = {{ shadow = {{ enabled = {"true" if enabled else "false"}, range = {rng}, render_power = {power}, color = {q(color)}, color_inactive = {q(inactive or color)}, '
        f'offset = "{off[0]} {off[1]}" }} }} }}')
    time.sleep(0.5)


def rgba_of(hex8):
    return tuple(int(hex8[i:i + 2], 16) for i in (0, 2, 4)), int(hex8[6:8], 16) / 255.0


def dev_contours(sel, box, scale):
    g = get(sel)
    if not g["contours"]:
        return None, g
    dv = pix.snapper(g["contours"], box, scale)
    return [[dv(x, y) for (x, y) in c] for c in g["contours"]], g


def sec_shadow():
    log("section 2s: shadows with an offset, border_size 0, an outline too large to draw")
    dsp('hl.dsp.focus({ workspace = "9" })')
    time.sleep(0.5)
    foot = spawn(FOOT, "foot")
    other = spawn(wev("wevS"), "wev")
    ga = spawn("quickshell -p /etc/glass/shell.qml > /tmp/qs-glass.log 2>&1", "org.quickshell", title="Glass A")
    gb = None
    for _ in range(40):
        m = [c for c in clients() if c["title"] == "Glass B" and c["mapped"]]
        if m:
            gb = m[0]["address"]
            break
        time.sleep(0.25)
    if not gb:
        rec("2s.glass-windows", False, f"no second see-through window; qs log: {machine.execute('tail -5 /tmp/qs-glass.log')[1]}")
        return
    sel = f"address:{foot}"
    BF, BO, BA, BB = (80, 70, 300, 200), (580, 70, 300, 200), (80, 400, 300, 200), (580, 400, 300, 200)
    GLASS = (("cross", ga, "cross:50%,40% cut:10", BA), ("ellipse", gb, "ellipse", BB))
    # one colour for every border, one for every shadow, whoever has the focus
    cfg('{ general = { border_size = 3, col = { active_border = "rgb(00ff00)", inactive_border = "rgb(00ff00)" } } }')

    def arrange(bf=BF, bo=BO):
        place(foot, *bf)
        place(other, *bo)
        for _, addr, _, b in GLASS:
            dsp(f'hl.dsp.window.move({{ x = {b[0]}, y = {b[1]}, window = "address:{addr}" }})')
        time.sleep(0.4)
        focus(foot)
        return box_of(foot), box_of(other)

    def glass_ok():
        return [box_of(addr) for _, addr, _, _ in GLASS] == [b for _, _, _, b in GLASS]

    setshape(sel, "rect")
    for _, addr, spec, _ in GLASS:
        setshape(f"address:{addr}", spec)
    st = status()
    lines = [l for l in st.splitlines() if ga in l or gb in l]
    rec("2s.glass-windows", len(lines) == 2 and all("builtin_border=hidden" in l for l in lines), " | ".join(lines)[:500])

    def one(tag, scale, bw, rng, off, bf, bo, zooms=False, power=1, colour=None, glass=True):
        # colour: the shadow's, as (rgb, alpha) or "gradient"; None: opaque black
        t = pix._rnd(bw * scale)
        park()
        img = shot(f"65-shadow-{tag}", settle=0.6)
        # a `rect` shape beside Hyprland's own border and shadow
        r_dev = rng * scale
        tol = 2 if abs(scale - round(scale)) < 1e-6 else math.ceil(128 * 0.75 * power / int(r_dev)) + 2
        r = pix.shadow_vs_hyprland(img, bf, bo, scale, bw, rng, off, tol)
        moved = max(abs(off[0]), abs(off[1])) * scale > t + r_dev + 2
        if colour is None:
            good = r["same_size"] and r["straight_n"] > 1000 and r["straight_bad"] == 0 and r["diag_darker"] == 0 and r["hypr_shaded"] > 200 and (r["hypr_solid"] > 200 or not moved)
            rec(f"2s.rect.{tag}.equals-hyprland-shadow", good,
                f"device box plugin {r['dev_shaped']} Hyprland {r['dev_plain']}, border {t} px, range {r_dev:g} px (Hyprland's {int(r_dev)}), render_power {power}, offset {off[0] * scale:g},{off[1] * scale:g} px; "
                f"beside the edges: {r['straight_n']} px, largest difference {r['straight_max']} levels, over {tol}: {r['straight_bad']} {r['examples'][:3]}; "
                f"out past the corners (square there, round here): {r['diag_n']} px, largest difference {r['diag_max']}, plugin darker by over {tol}: {r['diag_darker']}; "
                f"Hyprland's shadow: {r['hypr_shaded']} px shaded, {r['hypr_solid']} solid black beside the edges")
        else:
            # any colour: the same RGB as Hyprland's beside the edges, px for px (past the corners
            # the two differ by design, and which is the lighter depends on the colour)
            # and Hyprland's own solid colour is what the model of its shader says (so the
            # model the see-through shapes are judged by is Hyprland's, and the option took)
            model = None if colour == "gradient" else tuple(round(float(v)) for v in pix.hypr_shadow_rgb(colour[0], colour[1], BG))
            hs = r["hypr_solid_rgb"]
            good = r["same_size"] and r["straight_n"] > 1000 and r["straight_bad"] == 0 and r["hypr_seen"] > 200 and hs is not None and (model is None or max(abs(hs[i] - model[i]) for i in range(3)) <= 3)
            rec(f"2s.rect.{tag}.equals-hyprland-shadow", good,
                f"shadow colour {colour}, render_power {power}; device box plugin {r['dev_shaped']} Hyprland {r['dev_plain']}; the solid part on screen: plugin {r['plugin_solid_rgb']}, Hyprland {hs}, the model of Hyprland's shader {model}; "
                f"beside the edges: {r['straight_n']} px by exact RGB, largest difference {r['straight_max']} levels, over {tol}: {r['straight_bad']} (plugin, Hyprland) {r['examples'][:3]}; "
                f"Hyprland's shadow shows on {r['hypr_seen']} px; out past the corners {r['diag_n']} px, largest difference {r['diag_max']}")
        # the see-through windows: all of the shadow, and nothing under the shape
        for gname, addr, _, _ in GLASS if glass else ():
            bg_ = box_of(addr)
            dc, g = dev_contours(f"address:{addr}", bg_, scale)
            if not dc:
                rec(f"2s.{gname}.{tag}.shadow", False, f"no outline: {g}")
                continue
            kw = {} if colour is None else dict(shadow=colour[0], alpha=colour[1], linear=True, near=2)
            q = pix.shadow_of_shape(img, dc, t, r_dev, (off[0] * scale, off[1] * scale), power, bg=BG, **kw)
            rec(f"2s.{gname}.{tag}.shadow-is-filled", pix.shadow_ok(q, solid_min=200 if moved else 0),
                f"box={bg_}; solid zone {q['solid_n']} px (to be {q['solid_rgb']}), not shadow-coloured (hollow) {q['hollow']} {q['hollow_examples'][:2]}; falloff {q['falloff_n']} px, off the formula {q['falloff_bad']} {q['falloff_examples'][:2]}; "
                f"beyond it {q['beyond_n']} px, not background {q['beyond_bad']} {q['beyond_examples'][:2]}; under the shape {q['under_n']} px, not background {q['under_bad']} {q['under_examples'][:2]}")
        if zooms:
            A, B = pix.hypr_box(bf, scale), pix.hypr_box(bo, scale)
            pad = int(t + r_dev + max(abs(off[0]), abs(off[1])) * scale) + 12
            img.crop((max(0, A[0] - pad), max(0, A[1] - pad), min(img.size[0], B[2] + pad), min(img.size[1], B[3] + pad))).save(OUT / "crops" / f"{fname('65-shadow-' + tag)}-rect-and-hyprland.png")
            ox, oy = (1 if off[0] >= 0 else -1), (1 if off[1] >= 0 else -1)
            for nm, D in (("plugin", A), ("hyprland", B)):
                zoom(img, f"65-shadow-{tag}-{nm}-corner", (D[2] if ox > 0 else D[0]) + ox * 14, (D[3] if oy > 0 else D[1]) + oy * 14, half=40)
            for gname, addr, _, _ in GLASS:
                D = pix.hypr_box(box_of(addr), scale)
                img.crop((max(0, D[0] - pad), max(0, D[1] - pad), min(img.size[0], D[2] + pad), min(img.size[1], D[3] + pad))).save(OUT / "crops" / f"{fname('65-shadow-' + tag)}-{gname}.png")
                zoom(img, f"65-shadow-{tag}-{gname}-edge", (D[2] if ox > 0 else D[0]) + ox * 4, (D[1] + D[3]) / 2 + oy * 20, half=40)

    for scale in (1.6, 1.0):
        got = set_scale(scale)
        bf, bo = arrange()
        rec(f"2s.scale-{scale}", abs(got - scale) < 1e-3 and (bf, bo) == (BF, BO) and glass_ok(), f"monitor scale {got}; boxes {bf} {bo} {[box_of(a) for _, a, _, _ in GLASS]}")
        for rng in (4, 20):
            for off in ((0, 0), (30, 30), (-12, 20)):
                shadow_cfg(rng, off)
                one(f"r{rng}-o{off[0]}_{off[1]}@{scale}", scale, 3, rng, off, bf, bo, zooms=(off != (0, 0)) and (rng == 4 or scale == 1.6))

    # still at scale 1: Hyprland's default falloff (render_power 3), and the shadow's colour.
    # Hyprland premultiplies a shadow's colour in linear light, so a translucent colour is far
    # brighter than rgb * alpha; a `rect` shape's shadow is the same RGB as Hyprland's own, and
    # the see-through shapes' the colour Hyprland's shader gives (pix.hypr_shadow_rgb).
    shadow_cfg(20, (30, 30), power=3)
    one("r20-o30_30-p3@1.0", scale, 3, 20, (30, 30), bf, bo, power=3)
    for hex8, power in (("4080ff10", 3), ("1a1a1aee", 3), ("ff000080", 1), ("ffffff60", 3), ("4080ffff", 3)):
        shadow_cfg(20, (30, 30), power=power, color=f"rgba({hex8})")
        one(f"colour-{hex8}-p{power}@1.0", scale, 3, 20, (30, 30), bf, bo, power=power, colour=rgba_of(hex8), zooms=hex8 in ("4080ff10", "ff000080"))
    # a gradient, across the shadow's whole box as Hyprland's runs
    shadow_cfg(20, (30, 30), power=1, color='{ colors = { "rgba(ff0000c0)", "rgba(0000ffc0)" }, angle = 45 }')
    one("colour-gradient@1.0", scale, 3, 20, (30, 30), bf, bo, colour="gradient", glass=False, zooms=True)
    # a window that is not opaque: its alpha goes into the shadow before the colour is
    # premultiplied (a few frames after the alpha has settled, the shadow is drawn for it)
    shadow_cfg(20, (30, 30), power=1, color="rgba(ff000080)")
    cfg("{ decoration = { active_opacity = 0.6, inactive_opacity = 0.6 } }")
    time.sleep(1.0)
    one("colour-ff000080-window-alpha-0_6@1.0", scale, 3, 20, (30, 30), bf, bo, colour=((255, 0, 0), 0.6 * 128 / 255), glass=False)
    cfg("{ decoration = { active_opacity = 1.0, inactive_opacity = 1.0 } }")
    time.sleep(0.6)

    # two colours, color and color_inactive: the whole shadow changes with the focus, with
    # nothing else touching the window (a bare focus change, no move, no restack)
    RED, BLUE = (255, 0, 0), (0, 0, 255)
    SHAPED = [("rect", foot)] + [(n, a) for n, a, _, _ in GLASS]

    def bare_focus(addr):
        dsp(f'hl.dsp.focus({{ window = "address:{addr}" }})')

    def shadow_colours(img, scale, t, r_dev, offd):
        # for each shaped window: its solid shadow px, how many are red, how many blue, the rest
        res = {}
        for n, a in SHAPED:
            dc, g = dev_contours(f"address:{a}", box_of(a), scale)
            if not dc:
                res[n] = None
                continue
            red = pix.shadow_of_shape(img, dc, t, r_dev, offd, 1, bg=BG, shadow=RED, linear=True, near=3)
            blue = pix.shadow_of_shape(img, dc, t, r_dev, offd, 1, bg=BG, shadow=BLUE, linear=True, near=3)
            st = pix.shadow_solid_stats(img, dc, t, offd)
            res[n] = {"n": red["solid_n"], "red": red["solid_n"] - red["hollow"], "blue": blue["solid_n"] - blue["hollow"], "median": st["median"], "spread": st["spread"],
                      "whole": {"red": pix.shadow_ok(red, solid_min=200) if n != "rect" else None, "blue": pix.shadow_ok(blue, solid_min=200) if n != "rect" else None}}
        return res

    def judge(tag, res, focused):
        for n, _ in SHAPED:
            v = res[n]
            want = "red" if n == focused else "blue"
            # every solid px the right colour; for the see-through ones the falloff and the rest too
            ok = v is not None and v["n"] >= 200 and v[want] == v["n"] and v["whole"][want] is not False
            rec(f"2s.focus.{tag}.{n}-shadow-{'active' if n == focused else 'inactive'}-colour", ok, f"focus on {focused}: {n}'s solid shadow {v['n'] if v else 0} px, red (active) {v['red'] if v else '-'}, blue (inactive) {v['blue'] if v else '-'}, "
                f"median {v['median'] if v else '-'}, farthest from it {v['spread'] if v else '-'} levels" + ("" if v is None or n == "rect" else f"; falloff and surroundings as the {want} shadow's: {v['whole'][want]}"))

    for fscale in (1.0, 1.6):
        scale = set_scale(fscale)
        bf, bo = arrange()
        t, r_dev, offd = pix._rnd(3 * scale), 20 * scale, (30 * scale, 30 * scale)
        shadow_cfg(20, (30, 30), power=1, color="rgba(ff0000ff)", inactive="rgba(0000ffff)")
        focus(other)
        for _, a in SHAPED:
            nudge(a)
        park()
        img = shot(f"68-focus-none@{scale}", settle=0.6)
        judge(f"none@{scale}", shadow_colours(img, scale, t, r_dev, offd), None)
        # no animation (the rig's animations:enabled false): the colour jumps, as Hyprland's own does
        for n, a in SHAPED[1:] + SHAPED[:1]:
            bare_focus(a)
            img = shot(f"68-focus-{n}@{scale}", settle=1.0)
            judge(f"{n}@{scale}", shadow_colours(img, scale, t, r_dev, offd), n)
            if n == "cross":
                D = pix.hypr_box(box_of(a), scale)
                pad = int(t + r_dev + max(offd)) + 12
                img.crop((max(0, D[0] - pad), max(0, D[1] - pad), min(img.size[0], D[2] + pad), min(img.size[1], D[3] + pad))).save(OUT / "crops" / f"{fname(f'68-focus-cross@{scale}')}-cross.png")
        # with the fadeShadow animation (3 s, linear): a frame in the middle is one colour all over,
        # neither the old nor the new; the end is the new one, every px
        cfg("{ animations = { enabled = true } }")
        lua('hl.animation({ leaf = "fadeShadow", enabled = true, speed = 30, bezier = "linear" })')
        bare_focus(other)
        time.sleep(3.6)
        a = GLASS[1][1]
        bare_focus(a)
        time.sleep(0.6)
        machine.screenshot(fname(f"68-fade-mid@{scale}") + ".png")
        mid = shadow_colours(Image.open(OUT / f"{fname(f'68-fade-mid@{scale}')}.png").convert("RGB"), scale, t, r_dev, offd)["ellipse"]
        end = shadow_colours(shot(f"68-fade-end@{scale}", settle=3.6), scale, t, r_dev, offd)
        apart = lambda p, q: max(abs(p[i] - q[i]) for i in range(3))
        rec(f"2s.focus.fade@{scale}.mid-frame-one-colour", mid is not None and mid["n"] >= 200 and mid["spread"] <= 3 and apart(mid["median"], RED) >= 24 and apart(mid["median"], BLUE) >= 24,
            f"the ellipse's solid shadow under two seconds into a 3 s fade from blue to red: {mid['n'] if mid else 0} px, median {mid['median'] if mid else '-'}, farthest px from it {mid['spread'] if mid else '-'} levels (3 allowed), "
            f"exactly red {mid['red'] if mid else '-'}, exactly blue {mid['blue'] if mid else '-'}")
        judge(f"fade-end@{scale}", end, "ellipse")
        lua('hl.animation({ leaf = "fadeShadow", enabled = true, speed = 8, bezier = "default" })')
        cfg("{ animations = { enabled = false } }")
        focus(foot)

    # between two device px, and at another fractional scale
    scale = set_scale(1.6)
    bf, bo = arrange((83, 71, 297, 203), (583, 71, 297, 203))
    shadow_cfg(20, (30, 30))
    one("frac-r20-o30_30@1.6", scale, 3, 20, (30, 30), bf, bo)
    shadow_cfg(20, (30, 30), power=3)
    one("frac-r20-o30_30-p3@1.6", scale, 3, 20, (30, 30), bf, bo, power=3)
    scale = set_scale(1.25)
    bf, bo = arrange((80, 72, 300, 200), (580, 72, 300, 200))
    shadow_cfg(8, (24, -16))
    one("r8-o24_-16@1.25", scale, 3, 8, (24, -16), bf, bo, zooms=True)

    # border_size 0: no border, on a cut or a curve either (Hyprland draws
    # none); the shadow all the same
    scale = set_scale(1.6)
    bf, bo = arrange()
    shadow_cfg(20, (0, 0), enabled=False)
    cfg("{ general = { border_size = 0 } }")
    setshape(sel, "rect cut:14")
    time.sleep(0.5)
    park()
    img = shot("66-bs0-no-shadow", settle=0.8)
    A, B = pix.hypr_box(bf, scale), pix.hypr_box(bo, scale)
    footbg = img.getpixel(((A[0] + A[2]) // 2, (A[1] + A[3]) // 2))
    n_in, tot_in, ex_in = pix.exact_count(img, A, footbg)

    def round_box(D, pad=12):
        # px within `pad` of a device box, outside it, that are not exactly background
        return pix.exact_count(img, (D[0] - pad, D[1] - pad, D[2] + pad, D[3] + pad), BG)[0] - pix.exact_count(img, D, BG)[0]
    n_out = round_box(A)
    rec("2s.bs0.cut.no-border", n_in == 0 and n_out == 0 and tot_in > 10000,
        f"foot with rect cut:14 at border_size 0: inside its box {tot_in} px, not exactly its own {footbg}: {n_in} {ex_in[:3]}; in the 12 px round the box, not exactly background: {n_out}")
    rec("2s.bs0.hyprland-draws-none", round_box(B) == 0, f"the unshaped window beside it: {round_box(B)} px not background in the 12 px round its box")
    for gname, addr, _, _ in GLASS:
        D = pix.hypr_box(box_of(addr), scale)
        n, tot, ex = pix.exact_count(img, (D[0] - 12, D[1] - 12, D[2] + 12, D[3] + 12), BG)
        rec(f"2s.bs0.{gname}.nothing-drawn", n == 0 and tot > 10000, f"the see-through {gname} at border_size 0, no shadow: {n} of {tot} px not exactly background {ex[:4]}")
        zoom(img, f"66-bs0-{gname}-edge", D[2] - 30, (D[1] + D[3]) / 2 + 60, half=40)
    zoom(img, "66-bs0-cut-corner", A[0] + 10, A[1] + 10, half=40)
    crop(img, "66-bs0-cut", bf, scale)
    setshape(sel, "rect")
    shadow_cfg(20, (30, 30))
    one("bs0-r20-o30_30@1.6", scale, 0, 20, (30, 30), bf, bo, zooms=True)

    # an outline too large for its framebuffer (8192 device px a side): not
    # drawn, said once for the window however many frames go by
    cfg("{ general = { border_size = 3 } }")
    m0 = hlog_lines()
    place(foot, 0, 0, 5300, 300)
    for i in range(3):
        nudge(foot)
        time.sleep(0.3)
    big = box_of(foot)
    lines = hlog_since(m0, r"criticality-scram.*left out while theirs is that large")
    rec("2s.too-large.warned-once", alive() and len(lines) == 1 and "WARN" in lines[0] and big[2] * scale > 8192, f"box {big} ({big[2] * scale:g} device px wide); log lines: {[l[-230:] for l in lines[:3]]}")
    bf, bo = arrange()
    nudge(foot)
    shadow_cfg(20, (0, 0), enabled=False)
    park()
    img = shot("67-after-too-large", settle=0.6)
    g = get(sel)
    r = pix.check_outline(img, g["contours"], bf, scale, 3, ("A",)) if g["contours"] else {"bad": -1, "n": 0}
    more = hlog_since(m0, r"criticality-scram.*left out while theirs is that large")
    rec("2s.too-large.back-to-size", r["n"] > 0 and r["bad"] == 0 and len(more) == 1, f"outline at {bf} bad={r['bad']}/{r['n']}; warnings in all {len(more)}")

    # as it was for the sections after this one
    cfg('{ general = { border_size = 3, col = { active_border = "rgb(00ff00)", inactive_border = "rgb(ff0000)" } } }')
    cfg('{ decoration = { shadow = { enabled = false, range = 20, render_power = 3, offset = "0 0" } } }')
    mine = [l for l in hlog_since(m0, r"ERR|CRIT") if "criticality-scram" in l or "crit_" in l]
    rec("2s.no-ERR-from-the-plugin", len(mine) == 0, f"{mine[:3]}")
    for a in (foot, other, ga, gb):
        dsp(f'hl.dsp.window.close({{ window = "address:{a}" }})')
    time.sleep(1.0)
    dsp('hl.dsp.focus({ workspace = "1" })')
    time.sleep(0.5)


# ---------------------------------------------------------------- 3. pass-through
def sec_pass():
    log("section 3: pass-through")
    scale = monitor()["scale"]
    if S.get("other") and client(S["other"]):
        place(S["other"], 900, 500, 200, 150)
    if S.get("foot") and client(S["foot"]):
        place(S["foot"], 820, 40, 300, 200)
    B = spawn(wev("wevB"), "wev")
    place(B, 100, 100, 500, 350)
    A = spawn(wev("wevA"), "wev")
    place(A, 300, 200, 400, 300)
    S["A"], S["B"] = A, B
    ok, err = setshape(f"address:{A}", "cross:40%,40%")
    rec("3.set-cross", ok, err)
    cfg("{ plugin = { crit_shape = { input = 1 } } }")
    time.sleep(0.3)
    st = status()
    rec("3.hook-in", "input=1" in st and "hook in" in st, st.splitlines()[1] if len(st.splitlines()) > 1 else st)
    focus(A)
    park()
    shot("30-pass-setup")
    corner = (320, 220)  # A's top-left empty corner, over B
    inside = (500, 350)  # A's cross
    # hover into the corner: B gets the pointer (enter/motion), focus follows the mouse to B
    a0, b0 = wev_count("wevA", "motion|enter"), wev_count("wevB", "motion|enter")
    cursor(*corner)
    time.sleep(0.4)
    a1, b1 = wev_count("wevA", "motion|enter"), wev_count("wevB", "motion|enter")
    act = active()
    rec("3.hover-corner-reaches-under", b1 > b0 and a1 == a0, f"wevB motion/enter +{b1 - b0}, wevA +{a1 - a0}; active={act} (B={B}, A={A})")
    rec("3.follow-mouse-to-under", act == B, f"active={act}")
    # scroll in the corner: B scrolls
    a0, b0 = wev_count("wevA", "axis"), wev_count("wevB", "axis")
    alice("ydotool mousemove --wheel -x 0 -y -1")
    time.sleep(0.4)
    a1, b1 = wev_count("wevA", "axis"), wev_count("wevB", "axis")
    rec("3.scroll-corner-reaches-under", b1 > b0 and a1 == a0, f"wevB axis +{b1 - b0}, wevA +{a1 - a0}")
    # back onto A's shape: A again (A is still above B: follow_mouse doesn't raise)
    a0, b0 = wev_count("wevA", "enter"), wev_count("wevB", "leave")
    cursor(*inside)
    time.sleep(0.4)
    a1, b1 = wev_count("wevA", "enter"), wev_count("wevB", "leave")
    act = active()
    rec("3.hover-shape-back-to-top", a1 > a0 and act == A, f"wevA enter +{a1 - a0}, wevB leave +{b1 - b0}; active={act}")
    # click in the corner: B gets the button
    cursor(*corner)
    a0, b0 = wev_count("wevA", "button"), wev_count("wevB", "button")
    alice("ydotool click 0xC0")
    time.sleep(0.4)
    a1, b1 = wev_count("wevA", "button"), wev_count("wevB", "button")
    rec("3.click-corner-reaches-under", b1 >= b0 + 2 and a1 == a0, f"wevB button lines +{b1 - b0}, wevA +{a1 - a0}; active={active()}")
    shot("31-after-corner-click")
    # B was raised by the click; bring A back up
    focus(A)
    # click on the shape: A
    cursor(*inside)
    a0, b0 = wev_count("wevA", "button"), wev_count("wevB", "button")
    alice("ydotool click 0xC0")
    time.sleep(0.4)
    a1, b1 = wev_count("wevA", "button"), wev_count("wevB", "button")
    rec("3.click-shape-top", a1 >= a0 + 2 and b1 == b0, f"wevA button +{a1 - a0}, wevB +{b1 - b0}")
    # a held button: press on the shape, move into the corner, release: all A's
    a0, b0 = wev_count("wevA", "button|motion"), wev_count("wevB", "button|enter")
    alice("ydotool click 0x40")
    time.sleep(0.2)
    for (x, y) in ((450, 320), (400, 280), (350, 240), corner):
        cursor(x, y)
    alice("ydotool click 0x80")
    time.sleep(0.4)
    a1, b1 = wev_count("wevA", "button|motion"), wev_count("wevB", "button|enter")
    rec("3.held-button-stays", a1 > a0 + 2 and b1 == b0, f"wevA button/motion +{a1 - a0}, wevB button/enter +{b1 - b0}; wevA tail: {wev_tail('wevA', 3)!r}")
    # after the release, still in the corner: the pointer goes to B
    cursor(corner[0] + 2, corner[1] + 2)
    time.sleep(0.3)
    rec("3.after-release-corner-is-under", active() == B, f"active={active()}")

    # FocusLeave (float_leave = 1): A focused; pointer in A's empty corner over bare desktop keeps A
    focus(A)
    cfg("{ plugin = { crit_focus = { float_leave = 1 } } }")
    cursor(*inside)
    focus(A)
    bare_corner = (680, 220)  # A's top-right corner (A spans x 300..700), right of B (x 100..600)
    cursor(660, 240)
    cursor(*bare_corner)
    time.sleep(0.4)
    act1 = active()
    cursor(760, 220)  # out of A's box, bare desktop
    time.sleep(0.4)
    act2 = active()
    rec("3.focusleave-corner-keeps", act1 == A, f"pointer in A's empty corner over the desktop: active={act1} (A={A})")
    rec("3.focusleave-out-of-box-lets-go", act2 != A, f"pointer out of A's box onto the desktop: active={act2}")
    cfg("{ plugin = { crit_focus = { float_leave = 0 } } }")

    # modifier drag of B across A's corner (documented limit: the corner counts as A while dragging)
    focus(A)
    bb0 = box_of(B)
    cursor(150, 150)  # B's own part, left of A
    alice("ydotool key 125:1")
    alice("ydotool click 0x40")
    for i in range(10):
        alice("ydotool mousemove -x 20 -y 10")
        time.sleep(0.05)
    alice("ydotool click 0x80")
    alice("ydotool key 125:0")
    time.sleep(0.5)
    bb1 = box_of(B)
    shot("32-modifier-drag")
    rec("3.modifier-drag-across-corner", "NOTE", f"B box before {bb0} after {bb1} (moved by {bb1[0] - bb0[0]},{bb1[1] - bb0[1]}); active={active()}")

    # input 1 -> 0 -> 1
    place(B, 100, 100, 500, 350)
    focus(A)
    cfg("{ plugin = { crit_shape = { input = 0 } } }")
    time.sleep(0.2)
    st0 = status()
    cursor(*inside)
    cursor(*corner)
    time.sleep(0.3)
    act0 = active()
    cfg("{ plugin = { crit_shape = { input = 1 } } }")
    time.sleep(0.2)
    st1 = status()
    cursor(*inside)
    cursor(*corner)
    time.sleep(0.3)
    act1 = active()
    # resize_on_border: the outline's grab area (border_size + extend_border_grab_area = 18) stays A's
    cfg("{ general = { resize_on_border = true, extend_border_grab_area = 15 } }")
    focus(A)
    cursor(*inside)
    cursor(300 + 110, 200 + 40)  # 10 px left of the vertical bar, in the corner
    near = active()
    cursor(300 + 60, 200 + 40)   # 60 px from it
    far = active()
    cfg("{ general = { resize_on_border = false } }")
    rec("3.grab-area-round-outline", near == A and far == B, f"10 px from the outline active={near} (A={A}); 60 px active={far} (B={B})")
    rec("3.input-0-corner-is-top", "hook out" in st0 and act0 == A, f"input=0: {st0.splitlines()[1]}; corner hover active={act0}")
    rec("3.input-1-again", "hook in" in st1 and act1 == B, f"input=1: {st1.splitlines()[1]}; corner hover active={act1}")


# ---------------------------------------------------------------- 4. lifecycle
def sec_life():
    log("section 4: kill switches and lifecycle")
    scale = monitor()["scale"]
    # the other windows out of the way (workspace 3), so pixel counts are foot's alone
    for k in ("A", "B", "other"):
        if S.get(k) and client(S[k]):
            dsp(f'hl.dsp.window.move({{ workspace = "3", follow = false, window = "address:{S[k]}" }})')
    time.sleep(0.4)
    foot = S.get("foot")
    if not foot or not client(foot):
        foot = spawn(FOOT, "foot")
        S["foot"] = foot
    place(foot, 100, 100, 400, 300)
    focus(foot)
    cfg("{ plugin = { crit_shape = { input = 1 } } }")
    park()
    img = shot("40-before-disable")
    g = get(f"address:{foot}")
    r = pix.check_outline(img, g["contours"], box_of(foot), scale, 3, ("A",))
    rec("4.baseline-outline", r["n"] > 0 and r["bad"] == 0, f"bad={r['bad']}/{r['n']}")

    # enabled = 0 at runtime
    cfg("{ plugin = { crit_shape = { enabled = 0 } } }")
    time.sleep(0.4)
    st = status()
    img = shot("41-disabled")
    crop(img, "41-disabled", box_of(foot), scale)
    cnt = pix.count_classes(img, (100 * scale - 12, 100 * scale - 12, 500 * scale + 12, 400 * scale + 12))
    rec("4.disable.outline-gone", cnt.get("A", 0) + cnt.get("I", 0) < 20, f"border px round foot: {cnt}")
    rec("4.disable.status", "enabled=0" in st and "hook out" in st and "not shaped: disabled" in st, st.strip().replace("\n", " | ")[:500])
    cfg("{ plugin = { crit_shape = { enabled = 1 } } }")
    time.sleep(0.4)
    st = status()
    img = shot("42-reenabled")
    r = pix.check_outline(img, g["contours"], box_of(foot), scale, 3, ("A",))
    rec("4.reenable", "hook in" in st and r["bad"] == 0 and r["n"] > 0, f"{st.splitlines()[1]}; outline bad={r['bad']}/{r['n']}")

    # hyprctl reload: input back to 0 by design; the rule's shape back
    out = alice("hyprctl reload", check=False)[1]
    time.sleep(2.0)
    ensure_up("reload")
    st = status()
    rec("4.reload", "input=0" in st and "hook out" in st and "\"rect cut:14\" from rule shaped" in st, f"{out.strip()} :: " + st.strip().replace("\n", " | ")[:500])
    n = notes()
    rec("4.reload-no-notifications", len(n) == 0, f"{n}")

    # unload with shaped windows open (and the hook in), then load again
    cfg("{ plugin = { crit_shape = { input = 1 } } }")
    A = S.get("A")
    if A and client(A):
        setshape(f"address:{A}", "cross:40%,40%")
    time.sleep(0.3)
    m0 = hlog_lines()
    out = alice(f"hyprctl plugin unload {PLUGIN}", check=False)[1]
    time.sleep(1.0)
    ensure_up("unload")
    # the pointer through where the corners were, after unload
    cursor(320, 220)
    cursor(110, 110)
    cursor(500, 350)
    ensure_up("hover-after-unload")
    lst = alice("hyprctl plugin list", check=False)[1]
    img = shot("43-unloaded")
    cnt = pix.count_classes(img, (100 * scale - 12, 100 * scale - 12, 500 * scale + 12, 400 * scale + 12))
    rec("4.unload", alive() and "criticality-scram" not in lst, f"unload said {out.strip()!r}; plugin list {lst.strip()[:120]!r}; border px round foot {cnt.get('A', 0) + cnt.get('I', 0)}")
    out = alice(f"hyprctl plugin load {PLUGIN}", check=False)[1]
    time.sleep(1.5)
    ensure_up("load-again")
    st = status()
    rec("4.load-again", alive() and st.startswith("crit_shape 1"), f"load said {out.strip()!r}; " + st.strip().replace("\n", " | ")[:400])
    out = alice("hyprctl reload", check=False)[1]
    time.sleep(2.0)
    ensure_up("reload-after-load")
    st = status()
    rec("4.reload-after-load", "\"rect cut:14\" from rule shaped" in st, st.strip().replace("\n", " | ")[:400])
    lines = hlog_since(m0, r"criticality-scram|ERR")
    lines = [l for l in lines if "aquamarine" not in l]
    print("\n".join(lines[:60]))

    # SCRAM skipped for a shaped window; played for an unshaped one (control)
    machine.execute(f"su - alice -c 'export HYPRLAND_INSTANCE_SIGNATURE={SIG}; timeout 12 socat -u UNIX-CONNECT:/tmp/hypr/{SIG}/.socket2.sock - > /tmp/ev-scram.log 2>&1 &' >/dev/null 2>&1")
    time.sleep(0.3)
    f3 = spawn(FOOT, "foot")
    place(f3, 600, 400, 300, 200)
    lua(f'hl.plugin.scram.close("address:{f3}")')
    time.sleep(1.0)
    w3 = spawn(wev("wev3"), "wev")
    place(w3, 600, 400, 300, 200)
    lua(f'hl.plugin.scram.close("address:{w3}")')
    time.sleep(2.5)
    ev = machine.succeed("cat /tmp/ev-scram.log || true")
    sl = [l for l in ev.splitlines() if l.startswith("scram>>")]
    rec("4.scram-skipped-for-shaped", client(f3) is None and not any(l.endswith(",foot") for l in sl) and any(l.endswith(",wev") for l in sl), f"shaped foot {f3} closed={client(f3) is None}; unshaped wev {w3}; scram events {sl}")

    # killed (the client process)
    f4 = spawn(FOOT, "foot")
    place(f4, 600, 400, 300, 200)
    pid = client(f4)["pid"]
    machine.succeed(f"kill -9 {pid}")
    time.sleep(1.0)
    ensure_up("kill")
    st = status()
    img = shot("44-after-kill")
    cnt = pix.count_classes(img, (600 * scale - 12, 400 * scale - 12, 900 * scale + 12, 600 * scale + 12))
    rec("4.killed", alive() and client(f4) is None and f4 not in st and cnt.get("A", 0) + cnt.get("I", 0) < 20, f"border px where it was {cnt}")

    # another workspace and back
    sel = f"address:{foot}"
    dsp(f'hl.dsp.window.move({{ workspace = "2", follow = false, window = "{sel}" }})')
    time.sleep(0.5)
    st_away = status()
    img = shot("45-moved-away")
    cnt = pix.count_classes(img, (100 * scale - 12, 100 * scale - 12, 500 * scale + 12, 400 * scale + 12))
    dsp('hl.dsp.focus({ workspace = "2" })')
    time.sleep(0.6)
    park()
    img2 = shot("45-on-ws2")
    g2 = get(sel)
    r2 = pix.check_outline(img2, g2["contours"], box_of(foot), scale, 3, ("A", "I")) if g2["contours"] else {"bad": -1, "n": 0}
    dsp(f'hl.dsp.window.move({{ workspace = "1", follow = true, window = "{sel}" }})')
    time.sleep(0.6)
    park()
    img3 = shot("45-back")
    g3 = get(sel)
    r3 = pix.check_outline(img3, g3["contours"], box_of(foot), scale, 3, ("A", "I")) if g3["contours"] else {"bad": -1, "n": 0}
    rec("4.workspace-away-and-back", cnt.get("A", 0) + cnt.get("I", 0) < 20 and r2["n"] > 0 and r2["bad"] == 0 and r3["n"] > 0 and r3["bad"] == 0,
        f"left behind on ws1: {cnt.get('A', 0) + cnt.get('I', 0)} px; on ws2 outline bad={r2['bad']}/{r2['n']}; back bad={r3['bad']}/{r3['n']}")

    # fullscreen and back
    focus(foot)
    dsp(f'hl.dsp.window.fullscreen({{ mode = "fullscreen", action = "set", window = "{sel}" }})')
    time.sleep(0.8)
    st = status()
    g = get(sel)
    img = shot("46-fullscreen")
    rec("4.fullscreen-not-shaped", "not shaped: fullscreen" in st and not g["contours"], f"get why={g['why']}; {[l for l in st.splitlines() if foot in l]}")
    dsp(f'hl.dsp.window.fullscreen({{ mode = "fullscreen", action = "unset", window = "{sel}" }})')
    time.sleep(0.8)
    park()
    g = get(sel)
    img = shot("46-fullscreen-back")
    r = pix.check_outline(img, g["contours"], box_of(foot), scale, 3, ("A",)) if g["contours"] else {"bad": -1, "n": 0}
    rec("4.fullscreen-back", r["n"] > 0 and r["bad"] == 0, f"outline bad={r['bad']}/{r['n']} box={box_of(foot)}")

    # tiled: a rectangle, no outline (and no border: the rule hides Hyprland's)
    dsp(f'hl.dsp.window.float({{ action = "unset", window = "{sel}" }})')
    time.sleep(0.8)
    st = status()
    g = get(sel)
    park()
    img = shot("47-tiled")
    b = box_of(foot)
    cnt = pix.count_classes(img, (b[0] * scale - 8, b[1] * scale - 8, (b[0] + b[2]) * scale + 8, (b[1] + b[3]) * scale + 8))
    rec("4.tiled-rectangle", "not shaped: tiled" in st and not g["contours"] and cnt.get("A", 0) + cnt.get("I", 0) < 20, f"why={g['why']} box={b} border px {cnt.get('A', 0) + cnt.get('I', 0)}")
    dsp(f'hl.dsp.window.float({{ action = "set", window = "{sel}" }})')
    time.sleep(0.6)
    place(foot, 100, 100, 400, 300)
    g = get(sel)
    rec("4.float-again-shaped", bool(g["contours"]), f"why={g['why']}")

    # bad specs
    m0 = hlog_lines()
    cases = [
        ("typo", "crss:1"),
        ("empty", ""),
        ("too-many-parts", " | ".join(["rect"] * 17)),
        ("33-rects", "rects:" + ";".join(f"{i * 10},0,8,8" for i in range(33))),
        ("empty-result", "rect | hole:0,0,100%,100%"),
        ("poly-outside", "poly:5000 5000,5100 5000,5100 5100"),
        ("long", "rect " + "cut:1 " * 900),
    ]
    out = []
    for name, spec in cases:
        ok, err = setshape(sel, spec)
        time.sleep(0.2)
        g = get(sel)
        alive_now = alive()
        out.append(f"{name}: set={ok} err={err!r} -> get spec={g['spec'][:40] if g['spec'] else g['spec']!r} why={g['why']!r} contours={len(g['contours'])} alive={alive_now}")
        ensure_up(f"spec-{name}")
    ST(f'T.huge("{sel}", 10000, "/tmp/q/huge.txt")')
    huge = readq("huge.txt")
    g = get(sel)
    out.append(f"10000 rects: {huge.strip()!r} -> get why={g['why']!r} contours={len(g['contours'])}")
    ensure_up("spec-huge")
    st = status()
    print("\n".join(out))
    errs = [l for l in hlog_since(m0, r"criticality-scram") if "shape" in l]
    rec("4.bad-specs", alive(), " ; ".join(out) + " || status: " + [l for l in st.splitlines() if foot in l][0][:300] + f" || log lines {len(errs)}: {errs[:6]}")
    ok, err = setshape(f"address:0xdeadbeef", "rect")
    rec("4.no-such-window", not ok and "no such window" in err, err)
    clearshape(sel)
    img = shot("48-after-bad-specs")
    g = get(sel)
    r = pix.check_outline(img, g["contours"], box_of(foot), scale, 3, ("A", "I")) if g["contours"] else {"bad": -1, "n": 0}
    rec("4.after-bad-specs-rule-shape", g["spec"] == "rect cut:14" and r["bad"] == 0 and r["n"] > 0, f"spec={g['spec']} outline bad={r['bad']}/{r['n']}")


# ---------------------------------------------------------------- 5. darkroom
def sec_darkroom():
    log("section 5: darkroom stand-in (Quickshell, input nodraw)")
    scale = monitor()["scale"]
    m_dark = hlog_lines()
    for k in ("foot", "A"):
        if S.get(k) and client(S[k]):
            dsp(f'hl.dsp.window.move({{ workspace = "3", follow = false, window = "address:{S[k]}" }})')
    B = S.get("B")
    if not B or not client(B):
        B = spawn(wev("wevB"), "wev")
        S["B"] = B
    dsp(f'hl.dsp.window.move({{ workspace = "1", follow = false, window = "address:{B}" }})')
    time.sleep(0.4)
    place(B, 100, 100, 1000, 600)
    cfg("{ plugin = { crit_shape = { input = 1 } } }")
    qs = spawn("quickshell -p /etc/darkroom/shell.qml > /tmp/qs.log 2>&1", "org.quickshell", title="Exposure")
    time.sleep(1.5)
    b = box_of(qs)
    st = status()
    line = [l for l in st.splitlines() if qs in l]
    rec("5.rule", bool(line) and "\"input nodraw\" from rule shaped" in line[0] and "nodraw" in line[0] and "builtin_border=hidden" in line[0], line[0] if line else st)
    g = get(f"address:{qs}")
    print(g)
    park()
    img = shot("50-darkroom")
    crop(img, "50-darkroom", b, scale, pad=30)
    # nothing drawn round the mask: no border colour anywhere near the window
    cnt = pix.count_classes(img, (b[0] * scale - 12, b[1] * scale - 12, (b[0] + b[2]) * scale + 12, (b[1] + b[3]) * scale + 12))
    rec("5.no-outline", cnt.get("A", 0) + cnt.get("I", 0) + cnt.get("M", 0) < 10, f"box={b} contours={len(g['contours'])} pts={[len(c) for c in g['contours']]} classes {cnt}")
    # corners pass through to B; the bars are the darkroom's
    corner = (b[0] + 20, b[1] + 20)
    bar = (b[0] + 200, b[1] + 150)
    cursor(*bar)
    time.sleep(0.3)
    act_bar = active()
    b0 = wev_count("wevB", "button")
    cursor(*corner)
    time.sleep(0.3)
    act_corner = active()
    alice("ydotool click 0xC0")
    time.sleep(0.4)
    b1 = wev_count("wevB", "button")
    rec("5.corner-passes", act_bar == qs and act_corner == B and b1 >= b0 + 2, f"over the bar active={act_bar} (qs={qs}); in the corner active={act_corner} (B={B}); wevB buttons +{b1 - b0}")
    # an `input` window before its first commit with a region is no error
    mine = [l for l in hlog_since(m_dark, r"ERR|CRIT") if "criticality-scram" in l or "crit_" in l]
    quiet = [l for l in hlog_since(m_dark, r"criticality-scram") if "no input region yet" in l]
    rec("5.no-ERR-from-the-plugin", len(mine) == 0, f"{len(mine)} plugin ERR/CRIT lines since the darkroom section began {mine[:3]}; the first state said quietly: {quiet[:2]}")
    print(machine.execute("cat /tmp/qs.log | tail -20")[1])


# ---------------------------------------------------------------- 7. plain pictures to look at
SHOW_FOOT = "foot -c /etc/show/foot.ini -e sh /etc/show/term.sh"


def sec_show():
    log("section 7: plain pictures at scale 1.6, in ordinary colours")
    scale = set_scale(1.6)
    (OUT / "show").mkdir(exist_ok=True)
    dsp('hl.dsp.focus({ workspace = "8" })')
    time.sleep(0.5)
    cfg('{ general = { border_size = 2, col = { active_border = "rgb(33ccff)", inactive_border = "rgb(5a6068)" } }, '
        'misc = { background_color = "rgb(0c0f13)" }, plugin = { crit_shape = { input = 1 } } }')
    time.sleep(0.5)
    t1 = spawn(SHOW_FOOT, "foot")
    sel = f"address:{t1}"
    time.sleep(1.0)

    def save(name, img, boxes, pad=36):
        x0 = min(b[0] for b in boxes)
        y0 = min(b[1] for b in boxes)
        x1 = max(b[0] + b[2] for b in boxes)
        y1 = max(b[1] + b[3] for b in boxes)
        c = img.crop((max(0, int(x0 * scale) - pad), max(0, int(y0 * scale) - pad), min(img.size[0], int(x1 * scale) + pad), min(img.size[1], int(y1 * scale) + pad)))
        c.save(OUT / "show" / f"{name}.png")

    notes_ = []
    for name, spec in (("1-cross-terminal", "cross:64%,58% cut:14"), ("2-cut-corners", None), ("3-ellipse", "ellipse"), ("4-L-round-corners", "rects:0,0,100%,150;0,150,300,-0 round:18/18")):
        place(t1, 141, 93, 623, 431)
        if spec is None:
            clearshape(sel)
        else:
            setshape(sel, spec)
        time.sleep(0.4)
        focus(t1)
        park()
        img = shot(f"70-show-{name}", settle=1.4)
        save(name, img, [box_of(t1)])
        g = get(sel)
        notes_.append(f"{name}: {g['spec']!r} box={box_of(t1)} segments={sum(len(c) for c in g['contours'])}")
    rec("7.show.shapes", "NOTE", "; ".join(notes_))

    # two overlapping terminals, the shaped one on top, the pointer in its
    # empty corner over the one underneath
    t2 = spawn(SHOW_FOOT, "foot")
    time.sleep(1.0)
    setshape(f"address:{t2}", "rect")
    place(t2, 81, 62, 560, 380)
    place(t1, 301, 203, 623, 431)
    setshape(sel, "cross:64%,58% cut:14")
    time.sleep(0.3)
    focus(t2)
    focus(t1)
    cfg("{ cursor = { invisible = false } }")
    cursor(600, 400)
    cursor(352, 236)
    time.sleep(1.5)
    act = active()
    img = shot("70-show-5-pass-through", settle=0.5)
    save("5-pass-through-hover", img, [box_of(t1), box_of(t2)])
    rec("7.show.pass-through-hover", act == t2, f"pointer at 352,236: in the cross's empty top left corner, over the terminal underneath; active={act} (underneath={t2}, cross on top={t1})")
    cfg("{ cursor = { invisible = true } }")
    cfg('{ general = { border_size = 3, col = { active_border = "rgb(00ff00)", inactive_border = "rgb(ff0000)" } }, '
        'misc = { background_color = "rgb(808080)" }, plugin = { crit_shape = { input = 0 } } }')
    for a in (t1, t2):
        dsp(f'hl.dsp.window.close({{ window = "address:{a}" }})')
    time.sleep(1.0)
    dsp('hl.dsp.focus({ workspace = "1" })')
    time.sleep(0.5)
