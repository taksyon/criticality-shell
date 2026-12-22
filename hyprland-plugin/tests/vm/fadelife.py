# hyprland-plugin/tests/vm/fadelife.py
# Section fadelife of the test script (shapes-test.nix joins the parts;
# the helpers are shapes-test.py's): things done to a shaped window in the
# middle of its focus fade. After each: Hyprland alive, no error line of
# the plugin's, and the screen at rest again, which is what a fade that
# never ends would break (one more frame each time, for ever).
#
# The windows of these cases, and of section hostile after them: two foot
# (A and B, shaped by the rule) and a wev (O, unshaped) on workspace 6, in
# FW. The border fades over the `border` animation, the shadow over
# `fadeShadow`.
FADE_WS = "6"
FW = {}


def bare_focus(a):
    # the focus alone: nothing raised, nothing moved
    dsp(f'hl.dsp.focus({{ window = "address:{a}" }})')


def fade_speeds(border, shadow):
    # an animation's speed is its length in tenths of a second
    return (lua(f'hl.animation({{ leaf = "border", enabled = true, speed = {border}, bezier = "linear" }})'),
            lua(f'hl.animation({{ leaf = "fadeShadow", enabled = true, speed = {shadow}, bezier = "linear" }})'))


def fade_cfg(colour="rgba(ff000080)", inactive="rgba(0000ff80)", animations=True):
    # shadows on, the two colours apart, both fades 5 s long and linear
    cfg('{ general = { border_size = 3, col = { active_border = "rgb(00ff00)", inactive_border = "rgb(ff0000)" } }, '
        f'decoration = {{ active_opacity = 1.0, inactive_opacity = 1.0, shadow = {{ enabled = true, range = 20, render_power = 3, color = "{colour}", color_inactive = "{inactive}", offset = "30 30" }} }}, '
        f'animations = {{ enabled = {"true" if animations else "false"} }} }}')
    fade_speeds(50, 50)


def fade_windows(want=("A", "B", "O")):
    # the windows there, on the workspace, floating and in their places
    # (whatever a case did to them)
    if str(monitor()["activeWorkspace"]["id"]) != FADE_WS:
        dsp(f'hl.dsp.focus({{ workspace = "{FADE_WS}" }})')
        time.sleep(0.6)
    for k in want:
        if not FW.get(k) or not client(FW[k]):
            FW[k] = spawn(wev("wevF2"), "wev") if k == "O" else spawn(FOOT, "foot")
    for k, b in (("A", (80, 70, 300, 200)), ("B", (480, 70, 300, 200)), ("O", (880, 70, 250, 200))):
        if k not in want:
            continue
        c = client(FW[k])
        if str(c["workspace"]["id"]) != FADE_WS:
            dsp(f'hl.dsp.window.move({{ workspace = "{FADE_WS}", follow = false, window = "address:{FW[k]}" }})')
            time.sleep(0.5)
            c = client(FW[k])
        if not c["floating"]:
            dsp(f'hl.dsp.window.float({{ action = "enable", window = "address:{FW[k]}" }})')
            time.sleep(0.5)
        if (c["at"][0], c["at"][1], c["size"][0], c["size"][1]) != b:
            place(FW[k], *b)
            time.sleep(0.6)
    park()


def fade_to(a, mid=1.0, other=None, idle=2):
    # the focus elsewhere until nothing is drawn any more, then a bare
    # focus change: both fades start. The frames of its first `mid` seconds.
    bare_focus(other or FW["O"])
    wait_idle(idle)
    f0 = frames()
    bare_focus(a)
    time.sleep(mid)
    return frames() - f0


def sec_fadelife():
    log("section 8: the life of a focus fade (close, kill, unload, reload, animations, speeds, focus trading, workspaces, fullscreen, scale, alpha, DPMS, renderer reload)")
    K = {"idle": 2}
    cores0 = coredumps()
    left = close_all()
    FW.clear()
    set_scale(1.6)

    def fbs():
        out = machine.execute(f"grep -a -c 'Framebuffer \"crit_shape\" created' {hlog_path()}")[1].strip()
        return int(out.splitlines()[-1]) if out else 0

    def rss():
        return int(machine.succeed(f"awk '/^VmRSS/ {{print $2}}' /proc/{hypr_pid()}/status").strip())

    def quiet(tti):
        return ("%.1f s" % tti) if tti is not None else "NEVER in 14 s"

    def case(tag, fn, within=9.0):
        # fn does its thing to a fade and returns what it saw; then the
        # three things every case ends with
        log(f"8.{tag}")
        extra = ""
        m0 = fb0 = 0
        try:
            fade_cfg()
            fade_windows()
            m0, fb0 = hlog_lines(), fbs()
            extra = fn() or ""
        except Exception as e:
            print(tb())
            rec(f"8.{tag}.exception", False, f"{e!r}")
        ev = death(f"8.{tag}")
        if ev:
            crashed(ev)
            rec(f"8.{tag}", False, f"Hyprland died. {extra}")
            start_hypr()
            FW.clear()
            return False
        tti, hist = wait_idle(K["idle"])
        errs = plugin_errs(m0)
        nc = coredumps() - cores0
        ok = tti is not None and tti <= within and not errs and nc == 0
        rec(f"8.{tag}", ok,
            f"Hyprland alive; no more than {K['idle']} frames a second from {quiet(tti)} after the last action ({within} s allowed); (frames, CPU ticks) in each second since: {hist}; "
            f"plugin ERR lines: {errs[:3]}; Hyprland coredumps: {nc}; crit_shape framebuffers made meanwhile: {fbs() - fb0}. {extra}")
        return ok

    # ---- the measure itself: an idle desktop draws nothing, a fade does, and it ends
    fade_cfg()
    fade_windows()
    time.sleep(6.0)
    base = [frames_in(1.0) for _ in range(4)]
    K["idle"] = max(f for f, _ in base) + 2
    st_txt = status()
    n = fade_to(FW["A"], mid=2.0, idle=K["idle"])
    tti, hist = wait_idle(K["idle"])
    rec("8.control.idle-desktop-draws-nothing", max(f for f, _ in base) <= 3,
        f"three windows on screen, shadows on, nothing happening: (frames, CPU ticks) a second {base}; windows other sections left that would not close: {left}")
    rec("8.control.the-measure-sees-a-fade", n >= 8 and tti is not None and 1.0 <= tti <= 6.0,
        f"the first 2 s of a 5 s fade (border and fadeShadow at speed 50): {n} frames; then quiet from {quiet(tti)} "
        f"(about 3 s expected), windows since {hist}; status: " + st_txt.strip().replace("\n", " | ")[:400])

    # ---- 1. closed in the middle of a fade (the close animation draws a snapshot with the decorations in it)
    def c_close():
        c = spawn(FOOT, "foot")
        place(c, 280, 330, 300, 200)
        n = fade_to(c, idle=K["idle"])
        dsp(f'hl.dsp.window.close({{ window = "address:{c}" }})')
        time.sleep(0.4)
        gone = client(c) is None
        return f"{n} frames in the fade's first second, then closed; the client is gone: {gone}; status has it: {c in status()}"
    case("close-mid-fade", c_close)

    # ---- 2. the client killed in the middle of a fade
    def c_kill():
        c = spawn(FOOT, "foot")
        place(c, 280, 330, 300, 200)
        n = fade_to(c, idle=K["idle"])
        machine.succeed(f"kill -9 {client(c)['pid']}")
        time.sleep(0.6)
        return f"{n} frames in the fade's first second, then kill -9; the client is gone: {client(c) is None}; status has it: {c in status()}"
    case("kill-mid-fade", c_kill)

    # ---- 3. the plugin unloaded in the middle of a fade, and loaded again
    def c_unload():
        n = fade_to(FW["A"], idle=K["idle"])
        out = alice(f"hyprctl plugin unload {PLUGIN}", check=False)[1].strip()
        time.sleep(1.0)
        up = alive()
        lst = alice("hyprctl plugin list", check=False)[1].strip()[:80] if up else "-"
        q = frames_in(1.0) if up else None
        machine.screenshot("80-unloaded-mid-fade.png")
        out2 = alice(f"hyprctl plugin load {PLUGIN}", check=False)[1].strip() if up else "-"
        time.sleep(1.5)
        s = status() if alive() else "DEAD"
        return f"{n} frames in the fade's first second; unload said {out!r}, plugin list {lst!r}, (frames, ticks) in the second after {q}; load said {out2!r}; status {s.splitlines()[:2]}"
    case("unload-mid-fade-and-load", c_unload)

    # ---- 4. hyprctl reload in the middle of a fade (the plugin has just been loaded again)
    def c_reload():
        n = fade_to(FW["B"], idle=K["idle"])
        out = alice("hyprctl reload", check=False)[1].strip()
        time.sleep(0.5)
        return f"{n} frames in the fade's first second; reload said {out!r}; animations:enabled now {opt('animations:enabled') if alive() else '-'}"
    case("reload-mid-fade", c_reload)

    # ---- 5. animations:enabled off and on in the middle
    def c_anim():
        n = fade_to(FW["A"], idle=K["idle"])
        cfg("{ animations = { enabled = false } }")
        time.sleep(0.3)
        q = frames_in(1.0)
        cfg("{ animations = { enabled = true } }")
        time.sleep(0.3)
        q2 = frames_in(1.0)  # over is over: the fade must not come back
        bare_focus(FW["B"])
        time.sleep(0.6)
        cfg("{ animations = { enabled = false } }")
        time.sleep(0.2)
        cfg("{ animations = { enabled = true } }")
        return f"{n} frames in the fade's first second; (frames, ticks) in the second after animations went off {q}, after they came back {q2}; then a new fade cut the same way"
    case("animations-off-and-on-mid-fade", c_anim, within=3.0)

    # ---- 6. the animations' speeds changed in the middle, to ones Hyprland refuses too
    def c_speeds():
        n = fade_to(FW["A"], idle=K["idle"])
        r = [fade_speeds(1, 100)]  # the border's 0.1 s, the shadow's 10 s
        time.sleep(0.6)
        r.append(lua('hl.animation({ leaf = "fadeShadow", enabled = true, speed = 0, bezier = "linear" })'))
        r.append(lua('hl.animation({ leaf = "border", enabled = true, speed = 0, bezier = "linear" })'))
        r.append(lua('hl.animation({ leaf = "fadeShadow", enabled = true, speed = -3, bezier = "linear" })'))
        time.sleep(0.4)
        r.append(lua('hl.animation({ leaf = "fadeShadow", enabled = true, speed = 0.01, bezier = "linear" })'))
        r.append(lua('hl.animation({ leaf = "border", enabled = true, speed = 0.01, bezier = "linear" })'))
        time.sleep(0.4)
        q = frames_in(1.0)
        bare_focus(FW["B"])
        time.sleep(0.3)
        r.append(lua('hl.animation({ leaf = "fadeShadow", enabled = false })'))
        r.append(lua('hl.animation({ leaf = "border", enabled = false })'))
        bare_focus(FW["A"])
        return f"{n} frames in the fade's first second; hl.animation said {r}; (frames, ticks) in the second after both speeds went to 0.01: {q}"
    case("speeds-changed-mid-fade", c_speeds, within=3.0)

    # ---- 7. the slowest fade Hyprland allows (speed 100: 10 s) ends
    def c_slow():
        r = fade_speeds(100, 100)
        bare_focus(FW["O"])
        wait_idle(K["idle"])
        f0 = frames()
        bare_focus(FW["A"])
        time.sleep(1.0)
        return f"hl.animation said {r}; {frames() - f0} frames in the first second of a 10 s fade (about 9 s more expected)"
    case("slowest-fade-ends", c_slow, within=11.5)

    # ---- 8. the focus traded between two shaped windows as fast as hyprctl goes, for ten seconds
    def c_trade():
        fade_to(FW["A"], idle=K["idle"])
        script = (f"end=$(( $(date +%s) + 10 )); n=0\n"
                  f"while [ $(date +%s) -lt $end ]; do\n"
                  f"  hyprctl eval \"hl.dispatch(hl.dsp.focus({{ window = 'address:{FW['B']}' }}))\" >/dev/null 2>&1\n"
                  f"  hyprctl eval \"hl.dispatch(hl.dsp.focus({{ window = 'address:{FW['A']}' }}))\" >/dev/null 2>&1\n"
                  f"  n=$((n+2))\ndone\necho $n\n")
        b = base64.b64encode(script.encode()).decode()
        machine.succeed(f"echo {b} | base64 -d > /tmp/q/trade.sh; chmod 644 /tmp/q/trade.sh")
        r0, f0, c0, fb0 = rss(), frames(), cpu_ticks(), fbs()
        n = alice("sh /tmp/q/trade.sh", timeout=90).strip().splitlines()[-1]
        act = active()
        return (f"{n} focus changes in 10 s; {frames() - f0} frames, {cpu_ticks() - c0} CPU ticks (of 1000 a core) meanwhile; Hyprland's RSS {r0} -> {rss()} kB; "
                f"crit_shape framebuffers made meanwhile {fbs() - fb0}; focus ended on {'A' if act == FW['A'] else 'B' if act == FW['B'] else act}")
    case("focus-traded-for-10s", c_trade)

    # ---- 9. a fading window moved to another workspace and back
    def c_ws():
        n = fade_to(FW["A"], idle=K["idle"])
        sel = f"address:{FW['A']}"
        dsp(f'hl.dsp.window.move({{ workspace = "7", follow = false, window = "{sel}" }})')
        time.sleep(0.8)
        machine.screenshot("80-moved-away-mid-fade.png")
        dsp('hl.dsp.focus({ workspace = "7" })')
        time.sleep(0.6)
        bare_focus(FW["A"])
        time.sleep(0.5)
        dsp(f'hl.dsp.window.move({{ workspace = "{FADE_WS}", follow = true, window = "{sel}" }})')
        time.sleep(0.8)
        return f"{n} frames in the fade's first second; moved to workspace 7 and back; now on {client(FW['A'])['workspace']['id']}"
    case("workspace-move-mid-fade", c_ws)

    # ---- 10. to a special workspace, hidden there in the middle of a fade, and back
    def c_special():
        n = fade_to(FW["B"], idle=K["idle"])
        sel = f"address:{FW['B']}"
        r = [dsp(f'hl.dsp.window.move({{ workspace = "special:crit", follow = false, window = "{sel}" }})')]
        time.sleep(0.8)
        r.append(dsp('hl.dsp.workspace.toggle_special("crit")'))  # shown
        time.sleep(1.0)
        bare_focus(FW["B"])
        time.sleep(0.5)
        r.append(dsp('hl.dsp.workspace.toggle_special("crit")'))  # hidden in the middle of its fade
        time.sleep(0.8)
        r.append(dsp('hl.dsp.workspace.toggle_special("crit")'))  # shown again
        time.sleep(0.6)
        where = client(FW["B"])["workspace"]["name"]
        dsp(f'hl.dsp.window.move({{ workspace = "{FADE_WS}", follow = true, window = "{sel}" }})')
        time.sleep(0.8)
        sp = monitor().get("specialWorkspace", {}).get("name", "")
        if sp:
            dsp('hl.dsp.workspace.toggle_special("crit")')
            time.sleep(0.6)
        return f"{n} frames in the fade's first second; dispatchers said {r}; it was on {where!r}; now on {client(FW['B'])['workspace']['name']!r}"
    case("special-workspace-mid-fade", c_special)

    # ---- 11. fullscreen, maximised and tiled in the middle of a fade
    def c_fs():
        n = fade_to(FW["A"], idle=K["idle"])
        sel = f"address:{FW['A']}"
        r = []
        for mode in ("fullscreen", "maximized"):
            r.append(dsp(f'hl.dsp.window.fullscreen({{ mode = "{mode}", action = "set", window = "{sel}" }})'))
            time.sleep(0.7)
            r.append(dsp(f'hl.dsp.window.fullscreen({{ mode = "{mode}", action = "unset", window = "{sel}" }})'))
            time.sleep(0.5)
            bare_focus(FW["B"])
            time.sleep(0.3)
            bare_focus(FW["A"])
            time.sleep(0.5)
        r.append(dsp(f'hl.dsp.window.float({{ action = "disable", window = "{sel}" }})'))
        time.sleep(0.7)
        tiled = not client(FW["A"])["floating"]
        bare_focus(FW["B"])
        time.sleep(0.3)
        bare_focus(FW["A"])
        time.sleep(0.5)
        r.append(dsp(f'hl.dsp.window.float({{ action = "enable", window = "{sel}" }})'))
        time.sleep(0.6)
        return f"{n} frames in the fade's first second; dispatchers said {r}; it was tiled in between: {tiled}; floating again: {client(FW['A'])['floating']}"
    case("fullscreen-maximise-tile-mid-fade", c_fs)

    # ---- 12. the monitor's scale changed in the middle of a fade
    def c_scale():
        n = fade_to(FW["A"], idle=K["idle"])
        got = []
        for s, other in (("1", "B"), ("1.25", "A"), ("2", "B"), ("1.6", "A")):
            lua(f'hl.monitor({{ output = "", mode = "preferred", position = "auto", scale = "{s}" }})')
            time.sleep(1.2)
            got.append(monitor()["scale"])
            bare_focus(FW[other])
            time.sleep(0.5)
        return f"{n} frames in the fade's first second; scales in turn {got}, a focus change in each"
    case("scale-changed-mid-fade", c_scale)

    # ---- 13. the windows' own alpha changed and left below 1 (the shadow is drawn in linear light for it)
    def c_opacity():
        n = fade_to(FW["A"], idle=K["idle"])
        cfg("{ decoration = { active_opacity = 0.6, inactive_opacity = 0.8 } }")
        time.sleep(0.6)
        bare_focus(FW["B"])
        time.sleep(0.4)
        bare_focus(FW["A"])
        time.sleep(0.4)
        return f"{n} frames in the fade's first second; active_opacity 0.6, inactive_opacity 0.8 set and left standing, two focus changes"
    case("window-alpha-below-1-mid-fade", c_opacity)

    # ---- 14. DPMS off and on in the middle of a fade, a focus change while it is off
    def c_dpms():
        n = fade_to(FW["A"], idle=K["idle"])
        r = [dsp('hl.dsp.dpms({ action = "off" })')]
        time.sleep(1.5)
        q = frames_in(1.0)
        bare_focus(FW["B"])
        time.sleep(0.5)
        r.append(dsp('hl.dsp.dpms({ action = "on" })'))
        time.sleep(1.0)
        bare_focus(FW["A"])
        time.sleep(0.5)
        return f"{n} frames in the fade's first second; dispatchers said {r}; (frames, ticks) in a second with DPMS off {q}; dpmsStatus now {monitor().get('dpmsStatus')}"
    case("dpms-off-and-on-mid-fade", c_dpms)

    # ---- 15. the renderer reloaded in the middle of a fade (every shader and framebuffer made again)
    def c_renderer():
        n = fade_to(FW["A"], idle=K["idle"])
        r = [dsp('hl.dsp.force_renderer_reload()')]
        time.sleep(1.0)
        bare_focus(FW["B"])
        time.sleep(0.5)
        r.append(dsp('hl.dsp.force_renderer_reload()'))
        time.sleep(1.0)
        return f"{n} frames in the fade's first second; dispatchers said {r}, a focus change between the two"
    case("renderer-reload-mid-fade", c_renderer)

    # ---- the measure still sees a fade after all that, and the border is where it belongs
    try:
        fade_cfg()
        fade_windows()
        n = fade_to(FW["A"], mid=2.0, idle=K["idle"])
        tti, hist = wait_idle(K["idle"])
        img = shot("80-after-the-cases", settle=0.3)
        g = get(f"address:{FW['A']}")
        s = monitor()["scale"]
        r = pix.check_outline(img, g["contours"], box_of(FW["A"]), s, 3, ("A",)) if g["contours"] else {"bad": -1, "n": 0}
        rec("8.control.after-the-cases", n >= 8 and tti is not None and 1.0 <= tti <= 6.0 and r["n"] > 0 and r["bad"] == 0,
            f"the first 2 s of a 5 s fade: {n} frames; quiet from {quiet(tti)}, windows {hist}; then A's border on its outline in the active colour: bad={r['bad']}/{r['n']}; "
            f"Hyprland's RSS {rss()} kB")
    except Exception as e:
        print(tb())
        rec("8.control.after-the-cases", False, f"{e!r}")

    # as the rig's config has them
    cfg('{ animations = { enabled = false }, decoration = { shadow = { enabled = false, range = 20, render_power = 3, offset = "0 0" } } }')
    lua('hl.animation({ leaf = "border", enabled = true, speed = 10, bezier = "linear" })')
