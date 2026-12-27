# hypr/tests/standins-test.py
# The sections of the restart's VM suite (standins-test.nix runs this as its
# test script, with SECTIONS set).
import json
import shlex
import time
import traceback
from pathlib import Path

OUT = Path(machine.out_dir)
SIG = None
RESULTS = []
# a VM without a GPU is slow to take the pictures, and a new window slow to
# draw itself
SLOW = "CRITICALITY_STAND_INS_WAIT=16 CRITICALITY_STAND_INS_SETTLE=2500"


def alice(cmd, check=True):
    env = f"export HYPRLAND_INSTANCE_SIGNATURE={SIG} WAYLAND_DISPLAY=wayland-1 QT_QPA_PLATFORM=wayland; " if SIG else ""
    full = "su - alice -c " + shlex.quote(env + cmd)
    return machine.succeed(full) if check else machine.execute(full)[1]


def bg(cmd, log="/dev/null"):
    alice(f"({cmd}) >{log} 2>&1 </dev/null &")


def ctl(cmd):
    return alice("hyprctl " + cmd, False)


def lua(code):
    said = ctl("eval " + shlex.quote(code)).strip()
    if said != "ok":
        print("LUA", code[:200], "=>", said, flush=True)
    return said


def dsp(what):
    return lua(f"hl.dispatch(hl.dsp.{what})")


def clients():
    return json.loads(ctl("-j clients"))


def find(title, skip=(), wait=15):
    end = time.time() + wait
    while time.time() < end:
        for c in clients():
            if c["title"] == title and c["mapped"] and c["pid"] not in skip:
                return c
        time.sleep(0.1)
    raise Exception(f"no window {title}: {[(c['title'], c['pid']) for c in clients()]}")


def addr(title):
    return f'"address:{find(title)["address"]}"'


def check(name, ok, why=""):
    RESULTS.append((name, bool(ok), str(why)))
    print(f"CHECK {name}: {'PASS' if ok else 'FAIL'} {why}", flush=True)


def note(name, what):
    RESULTS.append((name, None, str(what)))
    print(f"NOTE {name}: {what}", flush=True)


def shot(name):
    alice(f"grim /tmp/q/{name}.png")
    machine.copy_from_machine(f"/tmp/q/{name}.png", "")


def term(title):
    """A neighbour, with every size it is ever told in its log."""
    bg(f"WAYLAND_DEBUG=1 foot -o colors-dark.alpha=0.8 -T {title} sh -c 'exec sleep 9999'", f"/tmp/q/{title}.log")
    return find(title)


def told(title):
    """Every size a neighbour was told, in turn."""
    out = machine.execute(f"grep -aoP 'xdg_toplevel[^ ]*configure\\(\\K[0-9]+, [0-9]+' /tmp/q/{title}.log")[1].split("\n")
    return [w for i, w in enumerate(out) if w and (i == 0 or out[i - 1] != w)]


def keyed(title):
    """How many keys a neighbour was sent."""
    return int(machine.execute(f"grep -ac 'wl_keyboard[^ ]*key(' /tmp/q/{title}.log")[1] or 0)


def windows(*list_):
    machine.succeed(f"echo {shlex.quote(json.dumps(list_))} > /tmp/q/windows.json; chmod 666 /tmp/q/windows.json")


def shell():
    bg("crit-shell -d")


def focus(title):
    dsp(f"focus({{ window = {addr(title)} }})")


def clear():
    for c in clients():
        machine.execute(f"kill {c['pid']}")
    for _ in range(50):
        machine.execute("pkill -u alice -x quickshell; pkill -u alice -x .quickshell-wra")
        if not clients():
            break
        time.sleep(0.1)
    machine.execute("rm -f /tmp/q/no-shell /tmp/q/slow /tmp/q/stop")
    alice("hyprctl reload")
    dsp('focus({ workspace = "1" })')
    time.sleep(0.5)


def state():
    """Each window as it stands, without what a new process changes."""
    return sorted(
        [c["title"], c["at"], c["size"], c["floating"], c["pinned"], c["fullscreen"], c["fullscreenClient"], c["workspace"]["name"], len(c["grouped"]), c["hidden"]]
        for c in clients()
    )


def order():
    """The floating windows from the lowest up."""
    said = ctl("repl " + shlex.quote('local t = {}; for _, w in ipairs(hl.get_windows()) do if w.floating then t[#t+1] = w.title end end; return table.concat(t, ",")'))
    return said.strip()


def active():
    return json.loads(ctl("-j activewindow") or "{}").get("title")


def standins():
    return [c for c in clients() if "\u2060" in c["title"]]


def restart(name, during=None, env="", screen=True):
    """Restart, watched. Gives what was seen: how long the script took, the
    boxes over time and the pictures that differ."""
    # the new shell opens its windows at the size they had, and so does the
    # old one (a window that was resized draws itself a hair differently)
    known = json.loads(machine.succeed("cat /tmp/q/windows.json"))
    now = {c["title"]: c["size"] for c in clients()}
    windows(*[w | {"w": now[w["title"]][0], "h": now[w["title"]][1]} for w in known if w["title"] in now])
    if screen:
        alice(f"{SLOW} crit-shell-restart")
        time.sleep(3)
    machine.execute("rm -f /tmp/q/stop")
    bg(f"watch-it boxes /tmp/q/{name}.boxes")
    if screen:
        bg(f"watch-it screen /tmp/q/{name}.screen")
    time.sleep(1.5)
    t0 = time.time()
    bg(f"{SLOW} {env} crit-shell-restart; echo $? > /tmp/q/{name}.code", f"/tmp/q/{name}.out")
    if during:
        during(t0)
    machine.wait_until_succeeds(f"test -s /tmp/q/{name}.code", timeout=40)
    took = time.time() - t0
    for _ in range(80):
        if not standins() and not alice("pgrep -f '[q]uickshell.*hypr/standins'", False).strip():
            break
        time.sleep(0.1)
    gone = time.time() - t0 - took
    time.sleep(0.8)
    machine.succeed("touch /tmp/q/stop")
    machine.wait_until_fails("pgrep -f '[w]atch.py'", timeout=60)
    code = machine.succeed(f"cat /tmp/q/{name}.code; rm /tmp/q/{name}.code").strip()
    rows = [json.loads(l) for l in machine.succeed(f"cat /tmp/q/{name}.boxes").splitlines()]
    pics = []
    if screen:
        pics = [json.loads(l) for l in machine.succeed(f"cat /tmp/q/{name}.screen").splitlines()]
        machine.copy_from_machine(f"/tmp/q/{name}.screen.png", "")
        for png in sorted({p["png"] for p in pics if "png" in p})[:12]:
            machine.copy_from_machine(png, "")
    machine.copy_from_machine(f"/tmp/q/{name}.boxes", "")
    if screen:
        machine.copy_from_machine(f"/tmp/q/{name}.screen", "")
    left = standins()
    check(f"{name}.no-standin-left", not left and "nil" in ctl("repl 'return tostring(_G.criticalityStandIns)'"), [c["title"] for c in left])
    check(f"{name}.exit", code == "0", code)
    errors = ctl("configerrors").strip()
    check(f"{name}.no-errors", not errors, errors)
    return {"took": took, "gone": gone, "rows": rows, "pics": pics}


def places(run, title):
    """Every box a window of that title had on the screen, in turn, as
    `title` is on it: the shell's own and the stand-ins are one."""
    seen = []
    for _, now in run["rows"]:
        for w in now.values():
            if w["title"].replace("\u2060", "") == title and w["at"][0] > -15000:
                box = [w["at"], w["size"]]
                if not seen or seen[-1] != box:
                    seen.append(box)
    return seen


def still(name, run, titles, seen=True, bar=False):
    for t in titles:
        p = places(run, t)
        check(f"{name}.{t}.one-place", len(p) == 1, p)
    if seen:
        # (the new shell's bar comes up over a fullscreen window for a
        # moment, as any layer does there)
        bad = [p for p in run["pics"] if "px" in p and not (bar and p["px"] < 26 * 1920 + 5)]
        total = run["pics"][-1].get("pictures") if run["pics"] else 0
        check(f"{name}.nothing-seen-to-change", total and not bad, f"{len(bad)} of {total} pictures differ: {bad[:4]}")
        note(f"{name}.end", f"the last picture against the first: {run['pics'][-1]['end']}")


def holes(name, run, title):
    """There was one window of that title on screen at every time."""
    gaps = [t for t, now in run["rows"] if not any(w["title"].replace("\u2060", "") == title and w["at"][0] > -15000 for w in now.values())]
    check(f"{name}.{title}.never-away", not gaps, gaps[:4])


def s_tiled():
    windows({"title": "Assistant", "color": "#c0103050"})
    term("One"); shell(); find("Assistant"); term("Two")
    focus("Assistant"); time.sleep(1.5)
    before = state(); n = told("One"), told("Two")
    lua("_G.made = {}; local make = hl.window_rule; hl.window_rule = function(t) local r = make(t); _G.made[#_G.made + 1] = r; return r end")
    r = restart("tiled")
    rules = ctl("repl " + shlex.quote("local on = 0; for _, r in ipairs(_G.made) do if r:is_enabled() then on = on + 1 end end; return on .. ' of ' .. #_G.made"))
    check("tiled.no-rule-left-on", rules.strip().startswith("0 of ") and not rules.strip().endswith(" 0"), rules)
    still("tiled", r, ["One", "Two", "Assistant"]); holes("tiled", r, "Assistant")
    check("tiled.same-after", state() == before, (before, state()))
    check("tiled.neighbours-told-nothing", (told("One"), told("Two")) == n, (n, told("One"), told("Two")))
    check("tiled.focus-back", active() == "Assistant", active())
    note("tiled.took", f"{r['took']:.2f} s, stand-ins gone {r['gone']:.2f} s later")
    for t, now in r["rows"]:
        print("ROW", round(t - r["rows"][0][0], 3), [(w["title"].encode("ascii", "replace").decode(), w["at"], w["size"], w["floating"]) for w in now.values()], flush=True)


def s_scram():
    """With the shell's plugin in, which plays the SCRAM over a window that
    closes: not over one whose stand-in has its place, nor over a stand-in."""
    def played():
        return machine.execute("grep -a '^scram>>' /tmp/q/scram.events")[1].split()

    windows({"title": "Assistant"}, {"title": "Float A", "color": "#502010"})
    ctl(f"plugin load {SCRAM}")
    try:
        check("scram.plugin-in", "criticality-scram" in ctl("plugin list"), ctl("plugin list"))
        term("One"); shell(); [find(t) for t in ("Assistant", "Float A")]; term("Two")
        focus("Assistant"); time.sleep(1.5)
        before = state()
        bg("exec socat -u UNIX-CONNECT:/tmp/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock -", "/tmp/q/scram.events")
        time.sleep(0.5)
        r = restart("scram")
        check("scram.none-over-a-restart", not played(), played())
        still("scram", r, ["One", "Two", "Assistant", "Float A"])
        check("scram.same-after", state() == before, (before, state()))
        # (and it does play, on any other close)
        n = len(played())
        machine.succeed(f"kill {find('Two')['pid']}"); time.sleep(2)
        check("scram.plays-on-another-close", [p.split(",")[1] for p in played()[n:]] == ["foot"], played())
        machine.succeed(f"kill {find('Assistant')['pid']}"); time.sleep(2)
        check("scram.plays-with-no-stand-in", len(played()) == n + 3, played())
    finally:
        machine.execute("pkill -x socat")
        ctl(f"plugin unload {SCRAM}")


def s_several():
    windows({"title": "Assistant"}, {"title": "Files", "color": "#502010", "delay": 400}, {"title": "Settings", "color": "#105020", "delay": 150})
    term("One"); shell(); [find(t) for t in ("Assistant", "Files", "Settings")]; term("Two")
    focus("Files"); time.sleep(1.5)
    before = state(); n = told("One"), told("Two")
    r = restart("several")
    still("several", r, ["One", "Two", "Assistant", "Files", "Settings"])
    check("several.same-after", state() == before, (before, state()))
    check("several.neighbours-told-nothing", (told("One"), told("Two")) == n, (n, told("One"), told("Two")))
    check("several.focus-back", active() == "Files", active())


def s_float():
    windows({"title": "Float A"}, {"title": "Float B", "color": "#502010"}, {"title": "Float P", "color": "#105020", "w": 200, "h": 150})
    term("One"); shell(); [find(t) for t in ("Float A", "Float B", "Float P")]
    term("Float-term"); term("Float-top")
    dsp(f"window.move({{ window = {addr('Float A')}, x = 100, y = 60 }})")
    dsp(f"window.move({{ window = {addr('Float B')}, x = 640, y = 300 }})")
    dsp(f"window.move({{ window = {addr('Float P')}, x = 950, y = -40 }})")
    dsp(f"window.pin({{ window = {addr('Float P')} }})")
    dsp(f"window.move({{ window = {addr('Float-term')}, x = 300, y = 200 }})")
    dsp(f"window.move({{ window = {addr('Float-top')}, x = 700, y = 100 }})")
    # one of the shell's under a terminal, one between two
    for t in ("Float P", "Float A", "Float-term", "Float B", "Float-top"):
        dsp(f'window.alter_zorder({{ mode = "top", window = {addr(t)} }})')
    focus("Float B")
    dsp(f'window.alter_zorder({{ mode = "top", window = {addr("Float-top")} }})')
    time.sleep(1.5)
    before = state(); z = order()
    r = restart("float")
    still("float", r, ["One", "Float A", "Float B", "Float P", "Float-term", "Float-top"])
    check("float.same-after", state() == before, (before, state()))
    check("float.same-order", order() == z, (z, order()))
    check("float.focus-back", active() == "Float B", active())


def s_full():
    for name, mode, title in (("full", "fullscreen", "Assistant"), ("maximised", "maximized", "Assistant"), ("full-float", "fullscreen", "Float A")):
        windows({"title": title})
        term("One"); shell(); find(title); term("Two")
        focus(title)
        dsp(f'window.fullscreen({{ mode = "{mode}", window = {addr(title)} }})'); time.sleep(1.5)
        before = state()
        r = restart(name)
        still(name, r, ["One", "Two", title], bar=mode == "fullscreen")
        check(f"{name}.same-after", state() == before, (before, state()))
        check(f"{name}.focus-back", active() == title, active())
        dsp(f'window.fullscreen({{ mode = "{mode}", window = {addr(title)} }})'); time.sleep(0.5)
        note(f"{name}.out-of-it", state())
        clear()


def s_spaces():
    ctl("output create headless"); time.sleep(1)
    mons = json.loads(ctl("-j monitors")); note("spaces.monitors", [(m["name"], m["x"], m["y"], m["scale"]) for m in mons])
    windows({"title": "Assistant"}, {"title": "Files", "color": "#502010"}, {"title": "Settings", "color": "#105020"}, {"title": "Float A"}, {"title": "Calendar"})
    term("One"); shell(); [find(t) for t in ("Assistant", "Files", "Settings", "Float A", "Calendar")]; term("Two")
    for t, ws in (("Assistant", "5"), ("Files", "special:tools"), ("Settings", "name:desk"), ("Two", "5")):
        dsp(f'window.move({{ window = {addr(t)}, workspace = "{ws}", follow = false }})')
    for t in ("Float A", "Calendar"):
        dsp(f'window.move({{ window = {addr(t)}, monitor = "{mons[1]["name"]}", follow = false }})')
    focus("One"); time.sleep(1.5)
    before = state(); act = active()
    where = [m["activeWorkspace"]["name"] for m in json.loads(ctl("-j monitors"))]
    r = restart("spaces")
    still("spaces", r, ["One", "Two", "Assistant", "Files", "Settings", "Float A", "Calendar"])
    check("spaces.same-after", state() == before, (before, state()))
    check("spaces.focus-kept", active() == act, (act, active()))
    now = [m["activeWorkspace"]["name"] for m in json.loads(ctl("-j monitors"))]
    check("spaces.same-workspaces-shown", now == where, (where, now))
    # and with the special workspace open and the keyboard in it
    dsp('workspace.toggle_special("tools")'); focus("Files"); time.sleep(1.5)
    before = state()
    r = restart("special")
    still("special", r, ["One", "Two", "Assistant", "Files", "Settings", "Float A", "Calendar"])
    check("special.same-after", state() == before, (before, state()))
    check("special.focus-back", active() == "Files", active())
    dsp('workspace.toggle_special("tools")')
    clear()
    ctl(f"output remove {mons[1]['name']}")


def s_group():
    for name, current, locked in (("group", "Assistant", False), ("group-behind", "Two", False), ("group-locked", "Assistant", True)):
        windows({"title": "Assistant"})
        term("One"); term("Two"); shell(); find("Assistant"); term("Three"); time.sleep(0.5)
        lua(f"""hl.dispatch(hl.dsp.group.toggle({{ window = {addr("Two")} }}))
            local g = hl.get_window({addr("Two")}).group
            g:add(hl.get_window({addr("Assistant")})); g:add(hl.get_window({addr("Three")}))""")
        lua(f"""local w = hl.get_window({addr(current)})
            for i, m in ipairs(w.group.members) do if m.title == "{current}" then hl.dispatch(hl.dsp.group.active({{ index = i, window = w }})) end end""")
        focus(current)
        if locked:
            dsp(f'group.lock({{ window = {addr(current)}, action = "enable" }})')
        time.sleep(1.5)
        tabs = "local t = {}; local g = hl.get_window(%s).group; for _, m in ipairs(g.members) do t[#t+1] = m.title end; return table.concat(t, ',') .. ' ' .. g.current.title .. ' ' .. tostring(g.locked)"
        before = state(); was = ctl("repl " + shlex.quote(tabs % addr("Two")))
        r = restart(name)
        still(name, r, ["One", "Two", "Assistant", "Three"])
        check(f"{name}.same-after", state() == before, (before, state()))
        now = ctl("repl " + shlex.quote(tabs % addr("Two")))
        check(f"{name}.same-tabs", now == was, (was, now))
        check(f"{name}.focus-back", active() == current, active())
        clear()
    # one that floats, under another program's window
    windows({"title": "Assistant"})
    term("One"); term("Two"); shell(); find("Assistant"); term("Float-top")
    lua(f"""hl.dispatch(hl.dsp.group.toggle({{ window = {addr("Two")} }}))
        hl.get_window({addr("Two")}).group:add(hl.get_window({addr("Assistant")}))""")
    focus("Assistant")
    dsp(f'window.float({{ window = {addr("Assistant")}, action = "enable" }})')
    dsp(f'window.alter_zorder({{ mode = "top", window = {addr("Float-top")} }})')
    time.sleep(1.5)
    before = state(); z = order()
    r = restart("group-floating")
    still("group-floating", r, ["One", "Two", "Assistant", "Float-top"])
    check("group-floating.same-after", state() == before, (before, state()))
    check("group-floating.under-what-it-was", z.endswith("Float-top") and order().endswith("Float-top"), (z, order()))
    check("group-floating.focus-back", active() == "Assistant", active())


def s_time():
    windows({"title": "Assistant"})
    term("One"); shell(); find("Assistant"); time.sleep(1)
    for i in range(3):
        for on in ("1", "0"):
            t0 = time.time()
            alice(f"CRITICALITY_STAND_INS={on} crit-shell-restart")
            note(f"time.{'with' if on == '1' else 'without'}.{i}", f"{time.time() - t0:.2f} s")
            time.sleep(4)


def typed(title):
    return machine.succeed(f"cat /tmp/q/{title}.typed").strip()


def s_keys():
    """What is typed while the shell is away goes nowhere."""
    windows({"title": "Assistant"})
    for t in ("One", "Two"):
        bg(f"foot -T {t} sh -c 'exec cat > /tmp/q/{t}.typed'"); find(t)
    shell(); find("Assistant")
    dsp("cursor.move({ x = 300, y = 300 })")
    focus("Assistant"); time.sleep(1)
    machine.succeed("echo 1.5 > /tmp/q/slow; chmod 666 /tmp/q/slow")
    pos = ctl("cursorpos")

    def typing(t0):
        while time.time() - t0 < 5:
            machine.execute("ydotool type --key-delay 10 'secret\\n'")
            time.sleep(0.1)

    r = restart("keys", during=typing, screen=False)
    check("keys.nothing-typed-elsewhere", typed("One") == typed("Two") == "", (typed("One"), typed("Two")))
    check("keys.focus-back", active() == "Assistant", active())
    check("keys.pointer-still", ctl("cursorpos") == pos, (pos, ctl("cursorpos")))
    # another window has the keyboard: it keeps it, under the same typing
    focus("Two"); time.sleep(0.5)
    machine.succeed("echo 1.5 > /tmp/q/slow; chmod 666 /tmp/q/slow")
    r = restart("keys-other", during=typing, screen=False)
    check("keys-other.focus-kept", active() == "Two", active())
    time.sleep(0.3)
    got = typed("Two").split("\n")
    check("keys-other.all-of-it-there", len(got) > 5 and set(got) == {"secret"}, got[:20])
    check("keys-other.nothing-typed-elsewhere", typed("One") == "", typed("One"))


def s_close():
    """input.focus_on_close = 1, by which the window under the pointer has
    the keyboard once the one that had it closes: not over a restart."""
    for name, title in (("close-over-itself", "Float A"), ("close-elsewhere", "Assistant"), ("close-float-elsewhere", "Float A")):
        windows({"title": "Assistant"}, {"title": "Float A", "color": "#502010"})
        for t in ("One", "Two"):
            bg(f"foot -T {t} sh -c 'exec cat > /tmp/q/{t}.typed'"); find(t)
        shell(); find("Assistant"); find("Float A")
        lua("hl.config({ input = { focus_on_close = 1 } })")
        # (over a terminal, all of it)
        dsp(f"window.move({{ window = {addr('Float A')}, x = 100, y = 60 }})")
        over = find("Float A" if name == "close-over-itself" else "Two")
        x, y = (over["at"][i] + over["size"][i] - 30 for i in (0, 1))
        lua("hl.config({ cursor = { no_warps = true } })")
        dsp(f"cursor.move({{ x = {x}, y = {y} }})")
        focus(title); time.sleep(1)
        under = [c["title"] for c in clients() if c["at"][0] <= x < c["at"][0] + c["size"][0] and c["at"][1] <= y < c["at"][1] + c["size"][1]]
        check(f"{name}.as-meant", (title in under) == (name == "close-over-itself") and set(under) & {"One", "Two"}, (under, ctl("cursorpos")))
        machine.succeed("echo 1.5 > /tmp/q/slow; chmod 666 /tmp/q/slow")
        before = state()

        def typing(t0):
            while time.time() - t0 < 6:
                machine.execute("ydotool type --key-delay 10 'secret\\n'")
                time.sleep(0.05)

        restart(name, during=typing, screen=False)
        check(f"{name}.nothing-typed-elsewhere", typed("One") == typed("Two") == "", (len(typed("One")), len(typed("Two"))))
        check(f"{name}.focus-back", active() == title, active())
        check(f"{name}.same-after", state() == before, (before, state()))
        check(f"{name}.setting-as-it-was", "int: 1" in ctl("getoption input:focus_on_close"), ctl("getoption input:focus_on_close"))
        clear()
    # the stand-ins gone all at once while the new window draws itself behind
    # its own: it has the place and the keyboard
    for name, title, full in (("close-cut-short", "Assistant", False), ("close-cut-short-full", "Assistant", True)):
        windows({"title": title})
        term("One"); shell(); find(title); term("Two")
        lua("hl.config({ input = { focus_on_close = 1 }, cursor = { no_warps = true } })")
        c = find("Two")
        dsp(f"cursor.move({{ x = {c['at'][0] + 30}, y = {c['at'][1] + 30} }})")
        focus(title)
        if full:
            dsp(f'window.fullscreen({{ mode = "fullscreen", window = {addr(title)} }})')
        time.sleep(1.5)
        before = state()

        def cut(t0):
            until(lambda: standins() and not any(c["title"] == title for c in clients()))
            check(f"{name}.reached", until(lambda: standins() and any(c["title"] == title for c in clients())))
            machine.execute("pkill -9 -u alice -f '[q]uickshell.*hypr/standins'")

        r = restart(name, during=cut, screen=False)
        still(name, r, ["One", "Two", title], seen=False)
        check(f"{name}.focus-back", active() == title, active())
        check(f"{name}.same-after", state() == before, (before, state()))
        clear()


def fronts():
    """Which windows Hyprland has as allowed over a fullscreen one."""
    return {c["title"]: c["allowedOverFullscreen"] for c in clients()}


def s_under():
    """Under another program's fullscreen or maximised window: what was
    hidden there stays hidden, what lay over it stays there."""
    for name, mode in (("under", "fullscreen"), ("under-maximised", "maximized")):
        windows({"title": "Assistant"}, {"title": "Float A", "color": "#502010"}, {"title": "Float B", "color": "#105020"})
        term("One"); shell(); [find(t) for t in ("Assistant", "Float A", "Float B")]; term("Two")
        term("Float-low"); term("Float-top"); term("Float-over")
        lua("hl.config({ misc = { on_focus_under_fullscreen = 2 } })")
        for t, x, y in (("Float-low", 60, 60), ("Float A", 160, 120), ("Float-top", 260, 180), ("Float-over", 700, 60), ("Float B", 760, 260)):
            dsp(f"window.resize({{ window = {addr(t)}, x = 330, y = 260 }})")
            dsp(f"window.move({{ window = {addr(t)}, x = {x}, y = {y} }})")
            dsp(f'window.alter_zorder({{ mode = "top", window = {addr(t)} }})')
        focus("Two")
        dsp(f'window.fullscreen({{ mode = "{mode}", window = {addr("Two")} }})'); time.sleep(0.5)
        # two of them are brought out over it, one of each
        for t in ("Float-over", "Float B"):
            dsp(f'window.alter_zorder({{ mode = "top", window = {addr(t)} }})')
        focus("Two"); time.sleep(1.5)
        before = state(); z = order(); f = fronts()
        check(f"{name}.as-meant", {t for t, over in f.items() if over} >= {"Float-over", "Float B"} and not any(f[t] for t in ("One", "Assistant", "Float-low", "Float A", "Float-top")), f)
        r = restart(name)
        still(name, r, ["One", "Two", "Assistant", "Float-low", "Float A", "Float-top", "Float-over", "Float B"], bar=mode == "fullscreen")
        check(f"{name}.same-after", state() == before, (before, state()))
        check(f"{name}.same-ones-in-front", {k: v for k, v in fronts().items() if k != "Two"} == {k: v for k, v in f.items() if k != "Two"}, (f, fronts()))
        check(f"{name}.same-order", order() == z, (z, order()))
        check(f"{name}.focus-back", active() == "Two", active())
        dsp(f'window.fullscreen({{ mode = "{mode}", window = {addr("Two")} }})'); time.sleep(0.5)
        check(f"{name}.same-order-out-of-it", order() == z, (z, order()))
        clear()
    # the fullscreen one on a workspace of its own, with a floating one
    # hidden there that lies over all of the shell's; and one of the
    # shell's own fullscreen, with a terminal over it
    for name in ("under-elsewhere", "under-its-own"):
        windows({"title": "Assistant"}, {"title": "Float A", "color": "#502010"})
        term("One"); shell(); find("Assistant"); find("Float A"); term("Two"); term("Float-top"); term("Float-over")
        if name == "under-elsewhere":
            full, there = "Two", "3"
            for t in ("Two", "Float-top"):
                dsp(f'window.move({{ window = {addr(t)}, workspace = "3", follow = false }})')
            dsp('focus({ workspace = "3" })'); focus("Two")
        else:
            full, there = "Assistant", "1"
            focus("Assistant")
        dsp(f'window.fullscreen({{ mode = "fullscreen", window = {addr(full)} }})'); time.sleep(0.5)
        dsp(f'window.alter_zorder({{ mode = "top", window = {addr("Float-over")} }})')
        dsp('focus({ workspace = "1" })')
        if name == "under-its-own":
            focus(full)
        time.sleep(1.5)
        before = state(); z = order(); f = fronts(); had = active()
        check(f"{name}.as-meant", f["Float-over"] and not f["Float-top"], f)
        r = restart(name)
        still(name, r, ["One", "Two", "Assistant", "Float A", "Float-top", "Float-over"], bar=True)
        check(f"{name}.same-after", state() == before, (before, state()))
        here = ("Float-top", "Float-over") + (("Float A", "One", "Two") if name == "under-its-own" else ())
        check(f"{name}.same-ones-in-front", all(fronts()[t] == f[t] for t in here), (f, fronts()))
        check(f"{name}.same-order", order() == z, (z, order()))
        check(f"{name}.focus-back", active() == had, (had, active()))
        clear()


def s_many():
    """Twenty floating windows, eight of them the shell's: Hyprland stops
    what an event has it do after 50 ms, and it is to be done long before."""
    mine = [f"Float {c}" for c in "ABCDEFGH"]
    windows(*[{"title": t, "w": 240, "h": 180} for t in mine])
    term("One"); shell(); [find(t) for t in mine]; term("Two")
    others = [f"Float-{i}" for i in range(12)]
    for t in others:
        term(t)
    every = [t for pair in zip(others, mine + [None] * 4) for t in pair if t]
    for i, t in enumerate(every):
        dsp(f"window.resize({{ window = {addr(t)}, x = 240, y = 180 }})")
        dsp(f"window.move({{ window = {addr(t)}, x = {30 + 45 * i}, y = {40 + 25 * i} }})")
    for full in (False, True):
        for t in every:
            dsp(f'window.alter_zorder({{ mode = "top", window = {addr(t)} }})')
        focus("Two")
        if full:
            dsp(f'window.fullscreen({{ mode = "fullscreen", window = {addr("Two")} }})')
        time.sleep(1.5)
        name = "many-hidden" if full else "many"
        before = state(); z = order(); f = fronts()
        lua("_G.longest = 0; _G.on_ = _G.on_ or hl.on; hl.on = function(e, f) return _G.on_(e, function(...) local t = os.clock(); f(...); _G.longest = math.max(_G.longest, os.clock() - t) end) end")
        r = restart(name, screen=False)
        check(f"{name}.same-after", state() == before, (before, state()))
        check(f"{name}.same-order", order() == z, (z, order()))
        check(f"{name}.same-ones-in-front", not full or {k: v for k, v in fronts().items() if k != "Two"} == {k: v for k, v in f.items() if k != "Two"}, (f, fronts()))
        took = ctl("repl 'return _G.longest * 1000'").strip()
        check(f"{name}.quick", 0 < float(took) < 25, f"the longest took {took} ms")


def s_again():
    """A second restart just after the first, whose stand-ins are up yet."""
    windows({"title": "Assistant"}, {"title": "Files", "color": "#502010"})
    term("One"); shell(); find("Assistant"); term("Two"); find("Files"); term("Three")
    focus("Files"); time.sleep(1.5)
    before = state(); n = {t: told(t) for t in ("One", "Two", "Three")}
    alice("CRITICALITY_STAND_INS_WAIT=16 CRITICALITY_STAND_INS_SETTLE=6000 crit-shell-restart")
    r = restart("again", screen=False)
    check("again.reached", any("\u2060" in w["title"] and w["at"][0] > -15000 for w in r["rows"][0][1].values()), [w["title"] for w in r["rows"][0][1].values()])
    still("again", r, ["One", "Two", "Three", "Assistant", "Files"], seen=False)
    check("again.same-after", state() == before, (before, state()))
    now = {t: told(t) for t in n}
    check("again.neighbours-told-nothing", now == n, (n, now))
    check("again.focus-back", active() == "Files", active())


def s_pseudo():
    """A pseudotiled window: smaller than its tile, and so again."""
    windows({"title": "Assistant", "w": 240, "h": 200})
    term("One"); shell(); find("Assistant"); term("Two")
    dsp(f'window.pseudo({{ window = {addr("Assistant")}, action = "enable" }})')
    for _ in range(6):
        # (it goes by the difference, from a size larger than its tile)
        dsp(f'window.resize({{ window = {addr("Assistant")}, x = 260, y = 220 }})')
    focus("Assistant"); time.sleep(1.5)
    before = state()
    check("pseudo.as-meant", find("Assistant")["size"] == [260, 220], before)
    r = restart("pseudo")
    still("pseudo", r, ["One", "Two", "Assistant"])
    check("pseudo.same-after", state() == before, (before, state()))
    dsp(f'window.pseudo({{ window = {addr("Assistant")}, action = "disable" }})'); time.sleep(0.5)
    size = find("Assistant")["size"]
    check("pseudo.and-out-of-it", size[0] * size[1] > 2 * 260 * 220, size)


def until(pred, wait=15):
    end = time.time() + wait
    while time.time() < end:
        if pred():
            return True
        time.sleep(0.02)
    return False


def s_reload():
    """hyprctl reload at each stage: it all comes right again."""
    stages = {
        "starting": lambda: until(lambda: "crit-shell-restart" in alice("pgrep -af crit-shell-restart", False)),
        "waiting": lambda: until(standins),
        "held": lambda: until(lambda: not any(c["title"] == "Assistant" for c in clients())),
        "back": lambda: until(lambda: find("Assistant", skip=old)),
    }
    windows({"title": "Assistant"}, {"title": "Float A", "color": "#502010"})
    term("One"); shell(); find("Assistant"); find("Float A"); term("Two")
    dsp(f"window.move({{ window = {addr('Float A')}, x = 100, y = 60 }})")
    focus("Assistant"); time.sleep(1.5)
    for stage, reached in stages.items():
        machine.succeed("echo 1 > /tmp/q/slow; chmod 666 /tmp/q/slow")
        dsp(f"window.move({{ window = {addr('Float A')}, x = 100, y = 60 }})")
        focus("Assistant"); time.sleep(0.5)
        before = state()
        old = {c["pid"] for c in clients()}

        def during(t0):
            check(f"reload-{stage}.reached", reached())
            ctl("reload")

        r = restart(f"reload-{stage}", during=during, screen=False)
        still(f"reload-{stage}", r, ["One", "Two"] + (["Assistant", "Float A"] if stage != "back" else []), seen=False)
        check(f"reload-{stage}.same-after", state() == before, (before, state()))
        check(f"reload-{stage}.focus-back", active() == "Assistant", active())
        time.sleep(1)


def options():
    """What a restart may have changed for a moment."""
    names = ("input:focus_on_close", "cursor:no_warps", "misc:new_float_force_onscreen", "group:auto_group", "animations:enabled")
    return [ctl(f"getoption {n}").strip().split("\n")[0] for n in names]


def s_fail():
    windows({"title": "Assistant"}, {"title": "Float A", "color": "#502010"})

    def desk():
        term("One"); shell(); find("Assistant"); find("Float A"); term("Two")
        focus("Assistant"); time.sleep(1.5)
        return state()

    was = options()

    def gone(name, r, within):
        check(f"{name}.standins-gone-in-time", r["gone"] < within, f"{r['gone']:.1f} s")
        check(f"{name}.options-as-they-were", options() == was, "")

    # the new shell does not come
    before = desk()
    machine.succeed("touch /tmp/q/no-shell")
    machine.execute("rm -f /tmp/q/x.code")
    t0 = time.time()
    bg("crit-shell-restart; echo $? > /tmp/q/x.code")
    until(standins); until(lambda: not standins(), 25)
    machine.wait_until_succeeds("test -s /tmp/q/x.code", timeout=30)
    check("no-shell.exit-1", machine.succeed("cat /tmp/q/x.code").strip() == "1")
    time.sleep(1)
    check("no-shell.no-standin-left", not standins(), standins())
    check("no-shell.tiles-close-up", sum(c["size"][0] * c["size"][1] for c in clients()) > 0.85 * 1200 * 750, state())
    check("no-shell.options-as-they-were", options() == was, (was, options()))
    note("no-shell.took", f"{time.time() - t0:.1f} s")
    clear()

    # one of the windows does not come
    before = desk()
    known = {c["title"]: c["size"] for c in clients()}

    def without(t0):
        until(standins)
        windows({"title": "Assistant", "w": known["Assistant"][0], "h": known["Assistant"][1]})

    r = restart("one-missing", during=without, screen=False)
    still("one-missing", r, ["One", "Two", "Assistant"], seen=False)
    gone("one-missing", r, 4)
    check("one-missing.the-rest-as-it-was", state() == [w for w in before if w[0] != "Float A"], state())
    clear()

    # the script killed outright, before and after the old shell has gone
    for name, when in (("killed-early", lambda: until(standins)), ("killed-late", lambda: until(lambda: not any(c["title"] == "Assistant" for c in clients())))):
        windows({"title": "Assistant"}, {"title": "Float A", "color": "#502010"})
        desk()
        machine.succeed("echo 2 > /tmp/q/slow; chmod 666 /tmp/q/slow")
        bg("crit-shell-restart")
        check(f"{name}.reached", when())
        machine.succeed("pkill -9 -u alice -f 'hypr/[r]estart.sh'")
        t0 = time.time()
        until(lambda: not standins() and not alice("pgrep -f '[q]uickshell.*hypr/standins'", False).strip(), 20)
        check(f"{name}.standins-gone-in-time", time.time() - t0 < 7, f"{time.time() - t0:.1f} s")
        check(f"{name}.no-errors", not ctl("configerrors").strip(), ctl("configerrors"))
        note(f"{name}.options", "as they were" if options() == was else "the closing layers' hold is left, as ever")
        clear()

    # the stand-ins killed while they hold the places
    desk()
    machine.succeed("echo 1 > /tmp/q/slow; chmod 666 /tmp/q/slow")

    def crash(t0):
        until(lambda: not any(c["title"] == "Assistant" for c in clients()))
        machine.execute("pkill -9 -u alice -f '[q]uickshell.*hypr/standins'")

    r = restart("standins-killed", during=crash, screen=False)
    gone("standins-killed", r, 1)
    check("standins-killed.windows-back", {"Assistant", "Float A"} <= {c["title"] for c in clients()}, state())
    clear()


def s_plain():
    """Where there is less to do, or it is asked not to."""
    windows({"title": "Assistant"})
    term("One"); shell(); find("Assistant"); term("Two"); focus("Assistant"); time.sleep(1.5)
    before = state()
    # twice at once
    def second(t0):
        # (it waits for the first one's stand-ins, then puts up its own)
        bg(f"{SLOW} crit-shell-restart; touch /tmp/q/second")
        machine.wait_until_succeeds("test -e /tmp/q/second", timeout=60)

    r = restart("twice", during=second, screen=False)
    still("twice", r, ["One", "Two", "Assistant"], seen=False)
    find("Assistant")
    check("twice.one-shell", len(alice("crit-shell list --all", False).split("Shell ID: criticality\n")) == 2, alice("crit-shell list --all", False))
    check("twice.no-standin-left", not standins(), standins())
    note("twice.after", state() == before)
    # animations off
    ctl("eval 'hl.config({ animations = { enabled = false } })'")
    r = restart("no-animations", screen=False)
    still("no-animations", r, ["One", "Two", "Assistant"], seen=False)
    check("no-animations.still-off", "false" in ctl("getoption animations:enabled") or ": 0" in ctl("getoption animations:enabled"), ctl("getoption animations:enabled"))
    ctl("reload"); time.sleep(0.5)
    # turned off: by the environment, by the settings
    for name, env, file in (("off-env", "CRITICALITY_STAND_INS=0", None), ("off-setting", "", '{ "windows": {\n "standIns" : false } }')):
        if file:
            alice("mkdir -p ~/.config/criticality; echo " + shlex.quote(file) + " > ~/.config/criticality/shell.json")
        before_ = state()
        r = restart(name, env=env, screen=False)
        check(f"{name}.none", not any("\u2060" in w["title"] for _, now in r["rows"] for w in now.values()))
        machine.execute("rm -f /home/alice/.config/criticality/shell.json")
        time.sleep(1)
    # a config that has its floating windows kept on the screen
    clear()
    windows({"title": "Assistant"})
    term("One"); shell(); find("Assistant"); term("Two"); focus("Assistant"); time.sleep(1)
    ctl("eval 'hl.config({ misc = { float_force_onscreen = 1 } })'")
    r = restart("kept-on-screen", screen=False)
    check("kept-on-screen.none", not any("\u2060" in w["title"] for _, now in r["rows"] for w in now.values()))
    ctl("reload")
    # no window open, and no shell running
    clear(); windows(); shell(); time.sleep(1.5)
    r = restart("no-windows", screen=False)
    note("no-windows.took", f"{r['took']:.2f} s")
    clear()
    r = restart("no-shell-running", screen=False)
    check("no-shell-running.started", "Shell ID: criticality\n" in alice("crit-shell list --all", False))


def s_lock():
    """Under a lock screen: every window keeps its place, no picture is
    taken, and the lock screen is all there is to see."""
    windows({"title": "Assistant"}, {"title": "Float A", "color": "#502010"})
    term("One"); shell(); find("Assistant"); find("Float A"); term("Two")
    dsp(f"window.move({{ window = {addr('Float A')}, x = 100, y = 60 }})")
    focus("Assistant"); time.sleep(1.5)
    before = state()
    machine.execute("rm -f /tmp/q/unlock")
    bg("quickshell -p /etc/lock.qml", "/tmp/q/lock.out")
    check("lock.locked", until(lambda: ctl("locked").strip() == "true"), ctl("locked"))
    time.sleep(1.5)
    r = restart("lock")
    still("lock", r, ["One", "Two", "Assistant", "Float A"])
    check("lock.held", any("\u2060" in w["title"] and w["at"][0] > -15000 for _, now in r["rows"] for w in now.values()))
    check("lock.still-locked", ctl("locked").strip() == "true", ctl("locked"))
    machine.succeed("touch /tmp/q/unlock")
    check("lock.unlocks", until(lambda: ctl("locked").strip() == "false"), ctl("locked"))
    time.sleep(1)
    check("lock.same-after", state() == before, (before, state()))
    note("lock.focus-after", active())
    # unlocked while the stand-ins hold the places: the keyboard is with one
    # of them then, and with its window afterwards
    # (Hyprland gives it to the window under the pointer: at the corner of
    # the tile, beside the floating one)
    c = find("Assistant")
    lua("hl.config({ cursor = { no_warps = true } })")
    dsp(f"cursor.move({{ x = {c['at'][0] + c['size'][0] - 20}, y = {c['at'][1] + 20} }})")
    focus("Assistant"); time.sleep(0.5)
    before = state()
    machine.execute("rm -f /tmp/q/unlock")
    bg("quickshell -p /etc/lock.qml", "/tmp/q/lock.out")
    check("unlock.locked", until(lambda: ctl("locked").strip() == "true"), ctl("locked"))
    time.sleep(1)
    machine.succeed("echo 2 > /tmp/q/slow; chmod 666 /tmp/q/slow")

    def unlock(t0):
        check("unlock.held", until(lambda: standins() and not any(c["title"] == "Assistant" for c in clients())))
        machine.succeed("touch /tmp/q/unlock")
        check("unlock.unlocked", until(lambda: ctl("locked").strip() == "false"), ctl("locked"))
        time.sleep(0.3)
        check("unlock.a-stand-in-has-it", (active() or "").startswith("Assistant\u2060"), active())

    r = restart("unlock", during=unlock, screen=False)
    still("unlock", r, ["One", "Two", "Assistant", "Float A"], seen=False)
    check("unlock.same-after", state() == before, (before, state()))
    check("unlock.focus-back", active() == "Assistant", active())


def s_rule():
    """The shell has a rule of its own for a window it puts back
    (Hypr.comeBackRule), made after the stand-ins' and turned off later."""
    def ruled(title, effects):
        return (f"_G.back = _G.back or {{}}; _G.back['{title}'] = hl.window_rule({{ match = {{ class = '^(org\\\\.quickshell)$', title = '^({title})$' }}, {effects} }})"
                f"; if _G.criticalityStandIns then _G.criticalityStandIns.expect('{title}') end")

    windows({"title": "Assistant", "rule": ruled("Assistant", "workspace = '1 silent', tile = true")},
            {"title": "Float A", "color": "#502010", "rule": ruled("Float A", "float = true, move = { 100, 60 }, pin = true")})
    term("One"); shell(); find("Assistant"); find("Float A"); term("Two")
    focus("Assistant"); time.sleep(1.5)
    before = state()
    r = restart("rule")
    still("rule", r, ["One", "Two", "Assistant", "Float A"])
    check("rule.same-after", state() == before, (before, state()))
    check("rule.focus-back", active() == "Assistant", active())


def s_layouts():
    """The other layouts, and the other scales."""
    windows({"title": "Assistant"}, {"title": "Files", "color": "#502010"})
    for name, scale, layout in (("master", "1.6", "master"), ("scrolling", "1.6", "scrolling"), ("scale-1", "1", "dwindle"), ("scale-1.25", "1.25", "dwindle")):
        machine.succeed(f"echo {scale} > /tmp/q/scale; chmod 666 /tmp/q/scale")
        ctl("reload")
        lua(f'hl.config({{ general = {{ layout = "{layout}" }} }})')
        time.sleep(1)
        windows({"title": "Assistant"}, {"title": "Files", "color": "#502010"})
        term("One"); shell(); find("Assistant"); find("Files"); term("Two")
        focus("Assistant"); time.sleep(1.5)
        before = state()
        r = restart(name)
        still(name, r, ["One", "Two", "Assistant", "Files"])
        check(f"{name}.same-after", state() == before, (before, state()))
        check(f"{name}.focus-back", active() == "Assistant", active())
        machine.execute("rm -f /tmp/q/scale")
        clear()


def s_real():
    """The shell itself (REAL: its package in this checkout) with the
    windows it puts back after a restart."""
    term("One")
    alice("mkdir -p ~/.config/criticality; echo '{}' > ~/.config/criticality/shell.json")
    bg("crit-shell -d")
    check("real.up", until(lambda: "namespace: criticality-shell" in ctl("layers"), 60))
    time.sleep(6)
    alice("crit-shell ipc call assistant-window open")
    title = next((c["title"] for c in [c for _ in range(1) if until(lambda: len(clients()) > 1, 20) for c in clients()] if c["class"] == "org.quickshell"), None)
    note("real.window", title)
    term("Two"); time.sleep(4)
    for name, on in (("real", "1"), ("real-off", "0")):
        focus(title); time.sleep(2)
        shot(f"{name}-before")
        before = state(); n = told("One"), told("Two")
        machine.execute("rm -f /tmp/q/stop")
        bg(f"watch-it boxes /tmp/q/{name}.boxes"); time.sleep(1)
        t0 = time.time()
        bg(f"{SLOW} CRITICALITY_STAND_INS={on} crit-shell-restart; echo $? > /tmp/q/{name}.code", f"/tmp/q/{name}.out")
        if on == "1":
            check("real.stood-in", until(standins, 15))
        machine.wait_until_succeeds(f"test -s /tmp/q/{name}.code", timeout=60)
        note(f"{name}.took", f"{time.time() - t0:.2f} s, exit {machine.succeed(f'cat /tmp/q/{name}.code').strip()}")
        time.sleep(6)
        machine.succeed("touch /tmp/q/stop"); machine.wait_until_fails("pgrep -f '[w]atch.py'", timeout=30)
        rows = [json.loads(l) for l in machine.succeed(f"cat /tmp/q/{name}.boxes").splitlines()]
        shot(f"{name}-after")
        if on == "1":
            still(name, {"rows": rows}, ["One", "Two", title], seen=False); holes(name, {"rows": rows}, title)
            check("real.same-after", state() == before, (before, state()))
            check("real.neighbours-told-nothing", (told("One"), told("Two")) == n, (n, told("One"), told("Two")))
            check("real.focus-back", active() == title, active())
            check("real.no-standin-left", not standins(), standins())
            check("real.no-errors", not ctl("configerrors").strip(), ctl("configerrors"))
        else:
            note("real-off.places", {t: places({"rows": rows}, t) for t in ("One", "Two", title)})


# the shell's own windows of the sections below: its key, its title
DESK = {"files": "Fuel handling", "settings": "Shell settings", "units": "Units", "calendar": "Shift calendar", "sysmon": "Parameter display"}


def first_start(settings="{}"):
    """The shell itself, with nothing kept from a section before."""
    machine.execute("rm -rf /tmp/criticality* /home/alice/.local/state/criticality")
    alice("mkdir -p ~/.config/criticality; echo " + shlex.quote(settings) + " > ~/.config/criticality/shell.json")
    bg("crit-shell -d", "/tmp/q/shell.out")


def desk():
    """The shell itself, with several of its windows about: three tiles
    between two terminals, one floating between two of theirs, one on another
    workspace beside a third."""
    first_start()
    check("desk.up", until(lambda: "namespace: criticality-shell" in ctl("layers"), 60))
    time.sleep(5)

    def open_(key):
        alice(f"crit-shell ipc call tools run {key}")
        find(DESK[key], wait=40)
        time.sleep(1)

    term("One"); open_("files"); open_("settings")
    # (it floats as it opens, where the others are tiles; a tile made of it
    # is then left one)
    opened = {k: find(DESK[k])["floating"] for k in ("files", "settings")}
    check("desk.settings-float", opened == {"files": False, "settings": True}, opened)
    dsp(f'window.float({{ window = {addr(DESK["settings"])}, action = "disable" }})')
    term("Two"); open_("sysmon")
    dsp('focus({ workspace = "3" })')
    open_("units"); term("Three")
    dsp('focus({ workspace = "1" })')
    open_("calendar")
    w = addr(DESK["calendar"])
    dsp(f'window.float({{ window = {w}, action = "enable" }})')
    dsp(f"window.move({{ window = {w}, x = 1010, y = 400 }})")
    term("Float-term"); term("Float-top")
    for t, x, y in (("Float-term", 850, 640), ("Float-top", 1500, 330)):
        dsp(f"window.resize({{ window = {addr(t)}, x = 330, y = 220 }})")
        dsp(f"window.move({{ window = {addr(t)}, x = {x}, y = {y} }})")
    for t in ("Float-term", DESK["calendar"], "Float-top"):
        dsp(f'window.alter_zorder({{ mode = "top", window = {addr(t)} }})')
    # each on something of its own
    alice("crit-shell ipc call settings section appearance", False)
    focus(DESK["settings"])
    time.sleep(6)


def restart_desk(name, go, after=6, least=5, had=None):
    """The shell gone and back by `go`, watched until its windows are all
    there again and `after` seconds more. `had`: the window that has the
    keyboard, where Hyprland can't say (a lock)."""
    before, z, had, there = state(), order(), had or active(), {t: told(t) for t in ("One", "Two", "Three", "Float-term", "Float-top")}
    old = {c["pid"] for c in clients() if c["class"] == "org.quickshell"}
    machine.execute("rm -f /tmp/q/stop")
    bg(f"watch-it boxes /tmp/q/{name}.boxes")
    bg(f"watch-it film /tmp/q/{name}.film", f"/tmp/q/{name}.film.out")
    machine.wait_until_succeeds(f"test -e /tmp/q/{name}.film.0.png", timeout=20)
    time.sleep(1)
    t0 = time.time()
    go()
    back = until(lambda: len([c for c in clients() if c["class"] == "org.quickshell" and "\u2060" not in c["title"] and c["pid"] not in old]) >= least, 60)
    note(f"{name}.back", f"all the windows after {time.time() - t0:.1f} s")
    check(f"{name}.all-back", back, [c["title"] for c in clients()])
    until(lambda: not standins(), 20)
    note(f"{name}.done", f"no stand-in after {time.time() - t0:.1f} s")
    time.sleep(after)
    machine.succeed("touch /tmp/q/stop"); machine.wait_until_fails("pgrep -f '[w]atch.py'", timeout=30)
    rows = [json.loads(l) for l in machine.succeed(f"cat /tmp/q/{name}.boxes").splitlines()]
    film = [json.loads(l) for l in machine.succeed(f"cat /tmp/q/{name}.film").splitlines()]
    for f in [f"/tmp/q/{name}.boxes", f"/tmp/q/{name}.film", f"/tmp/q/{name}.film.0.png"] + [f[1] for f in film if f[1]]:
        machine.copy_from_machine(f, "")
    for t, now in rows:
        print("ROW", round(t - t0, 3), [(w["title"].encode("ascii", "replace").decode(), w["at"], w["size"], w["floating"], w["workspace"]) for w in now.values() if w["at"][0] > -15000], flush=True)
    for t, png, part in film:
        print("FILM", round(t - t0, 3), png, part, flush=True)
    check(f"{name}.same-order", order() == z, (z, order()))
    check(f"{name}.focus-back", active() == had, (had, active()))
    check(f"{name}.no-standin-left", not standins(), standins())
    check(f"{name}.no-errors", not ctl("configerrors").strip(), ctl("configerrors"))
    return {"rows": rows, "film": film, "before": before, "told": there, "t0": t0}


def stood(name, r, seen=True):
    """Through it all, nothing on the screen moved, blinked or was told.
    `seen` False: not what the pictures say, where it is typed into or
    locked."""
    run = {"rows": r["rows"]}
    for t in ["One", "Two", "Three", "Float-term", "Float-top"] + list(DESK.values()):
        p = places(run, t)
        check(f"{name}.{t}.one-place", len(p) == 1, p)
    for t in DESK.values():
        holes(name, run, t)
    check(f"{name}.same-after", state() == r["before"], (r["before"], state()))
    now = {t: told(t) for t in r["told"]}
    check(f"{name}.neighbours-told-nothing", now == r["told"], (r["told"], now))
    if not seen:
        return
    # (a clock turns, a caret blinks, a figure is read anew: a window gone,
    # empty or laid out otherwise is far more than that)
    worst = {t: max(((f[2].get(t, 0), round(f[0] - r["t0"], 2), f[1]) for f in r["film"]), default=None) for t in r["film"][0][2]}
    note(f"{name}.seen", worst)
    check(f"{name}.nothing-seen-to-change", all(w[0] < 0.08 for w in worst.values()), worst)


def s_real_key():
    """The shell with several windows, restarted by its key."""
    desk()
    # (Ctrl+Super+Alt+R, on its release)
    r = restart_desk("key", lambda: machine.succeed("ydotool key 29:1 125:1 56:1 19:1 19:0 56:0 125:0 29:0"))
    stood("key", r)
    # what a tile floats at is as it was: its own, not the tile's
    # (settings': the size it opened at, which the shell keeps)
    kept = json.loads(alice("cat /tmp/criticality-window-settings"))
    dsp(f'window.float({{ window = {addr(DESK["settings"])}, action = "enable" }})'); time.sleep(1)
    size = find(DESK["settings"])["size"]
    check("key.floats-at-its-own-size", max(abs(size[0] - kept["fw"]), abs(size[1] - kept["fh"])) <= 1 and size[0] > 900, (size, kept))


def s_real_under():
    """... under another program's fullscreen window, with the keyboard going
    by the pointer as a window closes."""
    desk()
    lua("hl.config({ input = { focus_on_close = 1 }, misc = { on_focus_under_fullscreen = 2 } })")
    focus("One")
    dsp(f'window.fullscreen({{ mode = "fullscreen", window = {addr("One")} }})'); time.sleep(1)
    was = fronts()
    check("covered.as-meant", not any(was[t] for t in ("Two", "Float-term", "Float-top", DESK["calendar"], DESK["files"])), was)
    r = restart_desk("covered", lambda: bg(f"{SLOW} crit-shell-restart"))
    stood("covered", r)
    check("covered.same-ones-in-front", all(fronts()[t] == over for t, over in was.items() if t != "One"), (was, fronts()))


def s_real_hook():
    """... as the Home Manager hook does it, a config reload just before."""
    desk()

    def hook():
        ctl("reload")
        lua("hl.exec_cmd([==[crit-shell-restart crit-shell -d]==])")

    stood("hook", restart_desk("hook", hook))


def killed():
    shells = sorted({c["pid"] for c in clients() if c["class"] == "org.quickshell"})
    machine.succeed("kill -9 " + " ".join(map(str, shells)))
    until(lambda: not any(c["class"] == "org.quickshell" for c in clients()))
    time.sleep(1)
    bg("crit-shell -d")


def s_real_kill():
    """... killed outright, and started again: no stand-in, and the windows
    are back all the same."""
    desk()
    r = restart_desk("kill", killed)
    print("BEFORE", r["before"], flush=True); print("AFTER", state(), flush=True)
    was = {w[0]: (w[3], w[4], w[7]) for w in r["before"]}
    now = {w[0]: (w[3], w[4], w[7]) for w in state()}
    check("kill.same-workspace-float-and-pin", now == was, (was, now))
    check("kill.the-floating-one-in-its-place", [w for w in state() if w[0] == DESK["calendar"]] == [w for w in r["before"] if w[0] == DESK["calendar"]], state())
    note("kill.tiles", "as they were" if state() == r["before"] else (r["before"], state()))


NEIGHBOURS = ("One", "Two", "Three", "Float-term", "Float-top")


def typing(text, seconds, delay=15):
    """`text` typed over and over for so long, while all else goes on."""
    bg(f"end=$(($(date +%s) + {seconds})); while [ $(date +%s) -lt $end ]; do ydotool type --key-delay {delay} {shlex.quote(text)}; done")


def point_at(title, x, y):
    """The pointer so far into that window from its corner (from the far one
    where negative), and the keyboard left where it is."""
    c = find(title)
    x, y = (c["at"][i] + v + (c["size"][i] if v < 0 else 0) for i, v in enumerate((x, y)))
    lua(f"hl.config({{ cursor = {{ no_warps = true }} }}); hl.dispatch(hl.dsp.cursor.move({{ x = {x}, y = {y} }}))")
    time.sleep(0.5)


def s_real_close():
    """The shell with input.focus_on_close = 1, typed into all through its
    restart: no key goes to a terminal, whichever window the pointer is on."""
    desk()
    lua("hl.config({ input = { focus_on_close = 1 } })")
    for name, title, over in (("close-tile", DESK["settings"], "Two"), ("close-float", DESK["calendar"], DESK["calendar"])):
        focus(title)
        point_at(over, 30, 30)
        focus(title)
        time.sleep(1)
        check(f"{name}.as-meant", active() == title, active())
        n = {t: keyed(t) for t in NEIGHBOURS}

        def go():
            typing("zq", 25)
            time.sleep(1)
            bg(f"{SLOW} crit-shell-restart")

        r = restart_desk(name, go)
        machine.wait_until_fails("pgrep -x ydotool", timeout=40)
        stood(name, r, seen=False)
        now = {t: keyed(t) for t in NEIGHBOURS}
        check(f"{name}.nothing-typed-elsewhere", now == n, (n, now))
        check(f"{name}.setting-as-it-was", "int: 1" in ctl("getoption input:focus_on_close"), ctl("getoption input:focus_on_close"))
        # (the count means something: a terminal that has the keyboard)
    focus("Two"); time.sleep(0.5)
    n = keyed("Two")
    alice("ydotool type zq"); time.sleep(0.5)
    check("close.keys-are-counted", keyed("Two") > n, (n, keyed("Two")))


def s_real_again():
    """The shell restarted, and again as soon as the script is done, with
    windows of the first one yet to come."""
    desk()

    def go():
        alice(f"{SLOW} crit-shell-restart")
        up = standins()
        note("again.stand-ins-up-then", [c["title"] for c in up])
        first = {c["pid"] for c in clients() if c["class"] == "org.quickshell"}
        alice(f"{SLOW} crit-shell-restart")
        until(lambda: len([c for c in clients() if c["class"] == "org.quickshell" and "\u2060" not in c["title"] and c["pid"] not in first]) >= 5, 60)

    stood("again", restart_desk("again", go), seen=False)
    check("again.one-shell", alice("crit-shell list --all", False).count("Shell ID: criticality\n") == 1, alice("crit-shell list --all", False))


def s_real_unlock():
    """The shell restarted under a lock screen that is unlocked while the
    stand-ins hold the places."""
    desk()
    title = DESK["settings"]
    point_at(title, 30, -30)
    focus(title); time.sleep(0.5)
    machine.execute("rm -f /tmp/q/unlock")
    bg("quickshell -p /etc/lock.qml", "/tmp/q/lock.out")
    check("unlock.locked", until(lambda: ctl("locked").strip() == "true"), ctl("locked"))
    time.sleep(1)
    n = {}

    def go():
        bg(f"{SLOW} crit-shell-restart")
        check("unlock.held", until(lambda: standins() and not any(c["title"] == title for c in clients()), 30))
        machine.succeed("touch /tmp/q/unlock")
        check("unlock.unlocked", until(lambda: ctl("locked").strip() == "false"), ctl("locked"))
        time.sleep(0.3)
        check("unlock.a-stand-in-has-it", (active() or "").startswith(title + "\u2060"), active())
        n.update({t: keyed(t) for t in NEIGHBOURS})
        typing("zq", 12)

    # (under the lock no window is said to have the keyboard)
    r = restart_desk("unlock", go, had=title)
    stood("unlock", r, seen=False)
    now = {t: keyed(t) for t in NEIGHBOURS}
    check("unlock.nothing-typed-elsewhere", now == n, (n, now))


def in_box():
    """All that stands in the field with the keyboard, by its own copy."""
    alice("wl-copy nothing")
    alice("ydotool key 29:1 30:1 30:0 46:1 46:0 29:0"); time.sleep(0.5)
    return alice("wl-paste -n", False)


def alone(open_, title, wait=40, settings="{}"):
    """The shell with one window of its own beside a terminal, and the
    keyboard in it."""
    first_start(settings)
    check("alone.up", until(lambda: "namespace: criticality-shell" in ctl("layers"), 60))
    time.sleep(5)
    term("One")
    alice(open_)
    until(lambda: any(title(c) for c in clients()), wait)
    its = next(c for c in clients() if title(c))["title"]
    term("Two")
    lua("hl.config({ input = { focus_on_close = 1 } })")
    point_at("One", 30, 30)
    focus(its); time.sleep(3)
    return its


def typed_into(name, its, before, after, through):
    """Typed right up to the restart, and on through it: what was in by then
    is there, no key went elsewhere, and typing goes on where it was."""
    n = {t: keyed(t) for t in ("One", "Two")}
    was = state()
    t0 = time.time()
    # (the restart is asked for the moment the last key is down; `through`
    # is what is typed from then on)
    alice(f"ydotool type --key-delay 8 {shlex.quote(before)}; ({SLOW} crit-shell-restart; echo $? > /tmp/q/{name}.code) > /dev/null 2>&1 < /dev/null &")
    old = {c["pid"] for c in clients() if c["class"] == "org.quickshell" and "\u2060" not in c["title"]}
    typing(through, 6)
    back = until(lambda: any(c["title"] == its and c["pid"] not in old for c in clients()) and not standins(), 60)
    check(f"{name}.back", back, [c["title"] for c in clients()])
    note(f"{name}.took", f"{time.time() - t0:.1f} s with the typing")
    machine.wait_until_fails("pgrep -x ydotool", timeout=40)
    time.sleep(3)
    shot(f"{name}-after")
    check(f"{name}.focus-back", active() == its, active())
    check(f"{name}.same-after", state() == was, (was, state()))
    # (not a key of ours to a terminal, all through)
    now = {t: keyed(t) for t in n}
    check(f"{name}.nothing-typed-elsewhere", now == n, (n, now))
    alice(f"ydotool type --key-delay 8 {shlex.quote(after)}"); time.sleep(1)
    text = in_box()
    shot(f"{name}-end")
    check(f"{name}.all-of-it", text.startswith(before) and text.endswith(after) and set(text[len(before):-len(after)]) <= set(through), text)
    note(f"{name}.typed-meanwhile", len(text) - len(before) - len(after))
    check(f"{name}.no-errors", not ctl("configerrors").strip(), ctl("configerrors"))


def s_real_draft():
    """The assistant's window with half a message in its box."""
    its = alone("crit-shell ipc call assistant-window open", lambda c: c["class"] == "org.quickshell")
    note("draft.window", its)
    shot("draft-first")
    typed_into("draft", its, "half a question to be sent later", "and the end", "z")
    said = machine.execute("cat /tmp/q/claude.log 2>/dev/null")[1]
    check("draft.nothing-sent", "half" not in said, said[-600:])


def s_real_editor(name="editor", settings="{}"):
    """The editor in the shell itself, typed into up to the restart."""
    machine.succeed("printf 'first line\\n' > /tmp/q/notes.txt; chmod 666 /tmp/q/notes.txt")
    its = alone("crit-shell ipc call editor open /tmp/q/notes.txt", lambda c: c["class"] == "org.quickshell", settings=settings)
    note(f"{name}.window", its)
    note(f"{name}.processes", alice("crit-shell list --all", False).count("Shell ID: criticality"))
    shot(f"{name}-first")
    # (over what stands there: the box is all of what is typed)
    alice("ydotool key 29:1 30:1 30:0 29:0"); time.sleep(0.3)
    typed_into(name, its, "one two three four five six seven eight nine ten " * 6, " and the end", "z")
    check(f"{name}.file-as-it-was", machine.succeed("cat /tmp/q/notes.txt") == "first line\n", machine.succeed("cat /tmp/q/notes.txt"))


def s_real_editor_apart():
    """... and in a process of its own (editor.ownProcess)."""
    s_real_editor("editor-apart", '{"editor": {"ownProcess": true}}')


def s_real_kill_under():
    """... killed under another program's fullscreen window: what that hid
    is hidden again."""
    desk()
    lua("hl.config({ misc = { on_focus_under_fullscreen = 2 } })")
    focus("One")
    dsp(f'window.fullscreen({{ mode = "fullscreen", window = {addr("One")} }})'); time.sleep(0.5)
    dsp(f'window.alter_zorder({{ mode = "top", window = {addr("Float-top")} }})'); time.sleep(6)
    was = fronts()
    check("kill-covered.as-meant", was["Float-top"] and not any(was[t] for t in ("Two", "Float-term", DESK["calendar"], DESK["files"])), was)
    r = restart_desk("kill-covered", killed)
    print("BEFORE", r["before"], flush=True); print("AFTER", state(), flush=True)
    now = fronts()
    check("kill-covered.same-ones-in-front", all(now[t] == over for t, over in was.items() if t != "One"), (was, now))
    check("kill-covered.fullscreen-still", find("One")["fullscreen"] == 2, find("One"))


ALL = {k[2:]: v for k, v in list(globals().items()) if k.startswith("s_")}

machine.wait_for_unit("multi-user.target")
machine.succeed("mkdir -p /tmp/q; chmod 777 /tmp/q")
machine.execute("su - alice -c 'CRITICALITY_STAND_INS_WAIT=16 Hyprland --config /etc/rig.lua >/tmp/hyprland.out 2>&1 &' >/dev/null 2>&1")
if not until(lambda: machine.execute("ls /tmp/hypr/*/.socket.sock 2>/dev/null")[0] == 0, 40):
    print(machine.execute("head -c 6000 /tmp/hyprland.out")[1], flush=True)
    raise Exception("Hyprland did not start")
SIG = machine.succeed("ls /tmp/hypr").split()[0]
time.sleep(3)
print("CONFIG", ctl("configerrors"))

# (`real...` only by name: they need the shell's own package)

for name in [n for n in ALL if not n.startswith("real")] if SECTIONS == "all" else SECTIONS.split(","):
    print(f"### {name}", flush=True)
    try:
        ALL[name]()
    except Exception as e:
        traceback.print_exc()
        check(f"{name}.ran", False, repr(e)[:600])
        shot(f"{name}-broke")
        print(ctl("clients"), flush=True)
        print(machine.execute("tail -n 80 /tmp/q/shell.out /home/alice/.local/state/criticality/shell.log 2>/dev/null")[1], flush=True)
    clear()

check("hyprland.alive", ctl("version"))
check("hyprland.no-crash", "Hyprland" not in machine.execute("coredumpctl list --no-pager 2>/dev/null")[1])
machine.execute("cp /tmp/hypr/*/hyprland.log /tmp/q/hyprland.log")
machine.copy_from_machine("/tmp/q/hyprland.log", "")
machine.execute("touch /tmp/q/standins.out")
machine.copy_from_machine("/tmp/q/standins.out", "")
fails = [r for r in RESULTS if r[1] is False]
head = f"SUMMARY: {sum(r[1] is True for r in RESULTS)} passed, {len(fails)} failed"
print(head, flush=True)
(OUT / "results-summary.txt").write_text(
    head + "\n" + "".join(f"{'NOTE' if ok is None else 'PASS' if ok else 'FAIL'} {n}: {w}\n" for n, ok, w in RESULTS)
)
