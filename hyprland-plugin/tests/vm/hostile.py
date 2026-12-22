# hyprland-plugin/tests/vm/hostile.py
# Section hostile of the test script (shapes-test.nix joins the parts; the
# helpers are shapes-test.py's, the windows fadelife.py's): config values
# a user would not set on purpose. It runs last, because it starts
# Hyprland again more than once.
#
#  - render:cm_enabled, which Hyprland reads once, at start. On from the
#    start and off from the start a shaped window's shadow has the colour
#    of Hyprland's own. Changed while it runs it has not, until a restart:
#    a limit the plugin's README states, recorded as a NOTE.
#  - decoration:shadow:offset with a NaN in it, which Hyprland's config
#    takes. First what Hyprland does with it by itself, the plugin not
#    loaded; then with the plugin loaded and no shaped window; then with a
#    shaped window on screen. Where Hyprland dies of it by itself, a death
#    with the plugin loaded is Hyprland's own if no frame of the plugin's
#    is on the crashing stack: a NOTE with the stack, counted as provoked
#    (provoked()), not as a crash. Any other death here is a crash and a
#    FAIL.


def sec_hostile():
    log("section 9: hostile config (render:cm_enabled changed at runtime and off from the start, a NaN in decoration:shadow:offset)")
    close_all()
    FW.clear()
    RING = (6, 70)  # round a window's box, in device px: past its border, out to where a shadow at offset 30 30 ends

    def restart(config="/etc/rig.lua", plugin=True):
        # the running Hyprland told to exit, another started
        if alive():
            c0 = coredumps()
            went = stop_hypr()
            time.sleep(2.0)
            if not went or coredumps() != c0:
                rec(f"9.exit-before-{config.rsplit('/', 1)[-1]}", False, f"Hyprland told to exit: it went by itself: {went}; coredumps since: {coredumps() - c0}")
        start_hypr(config, plugin)
        FW.clear()

    def ring(img, box, scale=1.0):
        # px in the ring round a window that are not the background, and how many there are
        x, y, w, h = box
        a, b = RING
        X0, Y0, X1, Y1 = int(x * scale), int(y * scale), int((x + w) * scale), int((y + h) * scale)
        n_out, t_out, _ = pix.exact_count(img, (X0 - b, Y0 - b, X1 + b, Y1 + b), BG)
        n_in, t_in, _ = pix.exact_count(img, (X0 - a, Y0 - a, X1 + a, Y1 + a), BG)
        return n_out - n_in, t_out - t_in

    # ================================================================ colour management
    def solid_pair(tag):
        # the solid part of the shadow below a window (offset 30 30, range
        # 20): the median of a block, under the shaped foot and under the
        # unshaped wev
        park()
        im = shot(f"90-{tag}", settle=0.8)
        s = monitor()["scale"]
        res = {}
        for k in ("A", "O"):
            x, y, w, h = box_of(FW[k])
            cx, cy = int((x + w / 2) * s), int((y + h + 16) * s)
            px = [im.getpixel((cx + dx, cy + dy)) for dx in range(-5, 6) for dy in range(-3, 4)]
            res[k] = tuple(sorted(p[i] for p in px)[len(px) // 2] for i in range(3))
            res[k + "_spread"] = max(max(p[i] for p in px) - min(p[i] for p in px) for i in range(3))
        d = max(abs(res["A"][i] - res["O"][i]) for i in range(3))
        return res, d

    def cm_setup():
        fade_cfg(animations=False)
        fade_windows()
        set_scale(1.0)
        fade_windows()
        setshape(f"address:{FW['A']}", "rect")
        time.sleep(0.4)

    def cm_case(tag, cmset, limit=None):
        # limit: why a difference here is not judged (a NOTE then)
        try:
            if cmset is not None:
                cfg(f"{{ render = {{ cm_enabled = {cmset} }} }}")
                time.sleep(0.5)
            nudge(FW["A"])
            nudge(FW["O"])
            out = []
            worst = 0
            for hex8 in ("4080ff40", "ff000080", "ffffff60"):
                cfg(f'{{ decoration = {{ shadow = {{ color = "rgba({hex8})", color_inactive = "rgba({hex8})" }} }} }}')
                time.sleep(0.6)
                res, d = solid_pair(f"cm-{tag}-{hex8}")
                worst = max(worst, d)
                out.append(f"rgba({hex8}): plugin {res['A']} (spread {res['A_spread']}), Hyprland {res['O']} (spread {res['O_spread']}), apart {d}")
            v = opt("render:cm_enabled")
            up = alive()
            detail = f"render:cm_enabled {v}; Hyprland alive: {up}; the solid shadow on grey 128 at scale {monitor()['scale']}, under a shaped window and under an ordinary one: " + "; ".join(out)
            if limit:
                rec(f"9.cm.{tag}.shadow-against-hyprlands", "NOTE", f"{limit} Largest difference {worst} of 255. " + detail)
                rec(f"9.cm.{tag}.hyprland-alive", up, f"after render:cm_enabled = {cmset} at runtime and three shadow colours; plugin ERR lines in this Hyprland's log so far: {plugin_errs()[:3]}")
            else:
                rec(f"9.cm.{tag}.shadow-equals-hyprlands", up and worst <= 3, detail)
        except Exception as e:
            print(tb())
            rec(f"9.cm.{tag}.exception", False, f"{e!r}")

    try:
        cm_setup()
    except Exception as e:
        print(tb())
        rec("9.cm.setup.exception", False, f"{e!r}")
    cm_case("on-from-the-start", None)
    cm_case("off-at-runtime", "false",
            limit="A stated limit, not judged (hyprland-plugin/README.md, \"What the plugin leaves alone\"): Hyprland keeps the shader it compiled at start, the plugin reads the option as it stands, so the two differ until a restart.")
    cm_case("on-again-at-runtime", "true")
    ensure_up("9.cm")

    try:
        log("9.cm.off-from-the-start")
        restart("/etc/rig-nocm.lua")
        cm_setup()
        cm_case("off-from-the-start", None)
        # and a fade there
        fade_cfg()
        n = fade_to(FW["A"], mid=2.0)
        tti, hist = wait_idle()
        rec("9.cm.off-from-the-start.fade-ends", n >= 8 and tti is not None and tti <= 6.0,
            f"the first 2 s of a 5 s fade: {n} frames; quiet from {('%.1f s' % tti) if tti is not None else 'NEVER'}; (frames, CPU ticks) a second {hist}")
    except Exception as e:
        print(tb())
        rec("9.cm.off-from-the-start.exception", False, f"{e!r}")
    ensure_up("9.cm.off-from-the-start")

    # ================================================================ a NaN shadow offset
    NAN = "{ decoration = { shadow = { offset = { 0/0, 0 } } } }"

    def nan_ready(want):
        # shadows on, opaque black, nothing animated, scale 1, the windows of `want` alone
        fade_cfg(colour="rgba(000000ff)", inactive="rgba(000000ff)", animations=False)
        set_scale(1.0)
        fade_windows(want)

    def offset_now():
        return alice("hyprctl getoption decoration:shadow:offset", check=False)[1].strip().replace("\n", " ")[:120]

    def watch(where, sec, poke=None):
        # `sec` seconds, frames made by poke(): the death, if there is one
        end = time.time() + sec
        while time.time() < end:
            ev = death(where)
            if ev:
                return ev
            if poke:
                try:
                    poke()
                except Exception:
                    pass
            time.sleep(0.3)
        return death(where)

    # ---- 1. Hyprland by itself: the plugin not loaded
    stock = {"nothing": None, "window": None}  # None: not reached; False: lived; else the death
    nan_in = False
    try:
        log("9.nan.without-the-plugin")
        restart("/etc/rig-stock.lua", plugin=False)
        lst = alice("hyprctl plugin list", check=False)[1].strip()
        nan_ready(("O",))
        img = shot("90-nan-stock-before")
        n0, t0 = ring(img, box_of(FW["O"]))
        rec("9.nan.without-the-plugin.control", "criticality" not in lst and n0 > 500,
            f"Hyprland started with the rig's config less the plugin: plugin list {lst[:80]!r}; an ordinary window with Hyprland's own shadow at offset 30 30: {n0} of {t0} px round it are not the background")
        # nothing on screen
        dsp(f'hl.dsp.window.move({{ workspace = "7", follow = false, window = "address:{FW["O"]}" }})')
        time.sleep(0.8)
        said = cfg(NAN)
        nan_in = True
        ev = watch("9.nan.without-the-plugin.nothing-on-screen", 3.0)
        stock["nothing"] = ev or False
        if ev:
            provoked(ev, "Hyprland without the plugin, shadows on, a NaN shadow offset, no window on screen")
            rec("9.nan.without-the-plugin.nothing-on-screen", "NOTE", f"hl.config with offset = {{ 0/0, 0 }} said {said!r}; with no window on screen Hyprland died within 3 s. " + stack_text(ev))
        else:
            rec("9.nan.without-the-plugin.nothing-on-screen", "NOTE",
                f"hl.config with offset = {{ 0/0, 0 }} said {said!r}; getoption: {offset_now()}; with no window on screen Hyprland lived 3 s")
            # an ordinary window, with Hyprland's own shadow
            dsp(f'hl.dsp.window.move({{ workspace = "{FADE_WS}", follow = false, window = "address:{FW["O"]}" }})')
            ev = watch("9.nan.without-the-plugin.an-ordinary-window", 4.0, poke=lambda: nudge(FW["O"]))
            stock["window"] = ev or False
            if ev:
                provoked(ev, "Hyprland without the plugin, an ordinary window on screen with a shadow, a NaN shadow offset")
                rec("9.nan.without-the-plugin.an-ordinary-window", "NOTE",
                    "an ordinary window brought onto the screen with that offset, the plugin not loaded: Hyprland died within 4 s. " + stack_text(ev))
            else:
                img = shot("90-nan-stock-nan")
                n1, t1 = ring(img, box_of(FW["O"]))
                rec("9.nan.without-the-plugin.an-ordinary-window", "NOTE",
                    f"an ordinary window brought onto the screen with that offset, the plugin not loaded: Hyprland lived 4 s; {n1} of {t1} px round the window are not the background ({n0} with offset 30 30)")
    except Exception as e:
        print(tb())
        rec("9.nan.without-the-plugin.exception", False, f"{e!r}")
    ev = death("9.nan.without-the-plugin")
    if ev:  # one the steps above did not see
        if nan_in:
            provoked(ev, "Hyprland without the plugin, a NaN shadow offset")
            stock["window"] = stock["window"] or ev
            rec("9.nan.without-the-plugin.died-later", "NOTE", "Hyprland without the plugin died with that offset. " + stack_text(ev))
        else:
            crashed(ev)
    by_itself = stock["nothing"] or stock["window"]
    ref = ("as it does with nothing on screen and the plugin not loaded (9.nan.without-the-plugin.nothing-on-screen)" if stock["nothing"]
           else "as it does with an ordinary window and the plugin not loaded (9.nan.without-the-plugin.an-ordinary-window)")

    def judge(cid, ev, what, same_without):
        # a death with the plugin loaded: Hyprland's own, or a crash
        if same_without and ev["in_plugin"] is False:
            provoked(ev, what)
            rec(cid, "NOTE", f"{what}: Hyprland died, {ref}, and no frame of the plugin's is on the crashing stack: Hyprland's own, and the plugin cannot be tested past it. " + stack_text(ev))
        elif same_without and ev["in_plugin"] is None:
            provoked(ev, what)
            rec(cid, "NOT TESTED", f"{what}: Hyprland died, {ref}; the VM has no stack of it, so whose it is cannot be told. " + stack_text(ev))
        else:
            crashed(ev)
            why = "a frame of the plugin's is on the crashing stack" if ev["in_plugin"] else "Hyprland without the plugin lives through the same"
            rec(cid, False, f"{what}: Hyprland died, and {why}. " + stack_text(ev))

    # ---- 2. the plugin loaded, no shaped window anywhere
    p1 = None
    nan_in = False
    try:
        log("9.nan.plugin-loaded.an-ordinary-window")
        restart()
        nan_ready(("O",))
        st0 = status().splitlines()
        said = cfg(NAN)
        nan_in = True
        p1 = watch("9.nan.plugin-loaded.an-ordinary-window", 4.0, poke=lambda: nudge(FW["O"])) or False
        what = "the plugin loaded, no shaped window anywhere, an ordinary window on screen with a shadow, offset = { 0/0, 0 }"
        if p1:
            judge("9.nan.plugin-loaded.an-ordinary-window", p1, what, bool(by_itself))
        else:
            rec("9.nan.plugin-loaded.an-ordinary-window", True, f"{what}: hl.config said {said!r}; Hyprland lived 4 s; plugin ERR lines: {plugin_errs()[:3]}; status {st0[:1]}")
            cfg('{ decoration = { shadow = { offset = "30 30" } } }')
    except Exception as e:
        print(tb())
        rec("9.nan.plugin-loaded.an-ordinary-window.exception", False, f"{e!r}")
    ev = death("9.nan.plugin-loaded")
    if ev:
        p1 = ev
        judge("9.nan.plugin-loaded.died-later", ev, "the plugin loaded, no shaped window anywhere", bool(by_itself) and nan_in)

    # ---- 3. a shaped window on screen, and no other window
    p2 = None
    nan_in = False
    what = "a shaped window on screen with its shadow, no other window, offset = { 0/0, 0 }"
    if stock["nothing"]:
        # (it would die before anything of the plugin's is drawn: nothing to learn)
        rec("9.nan.shaped-window", "NOTE", "not run: Hyprland dies of that offset with shadows on and nothing on screen, the plugin not loaded (9.nan.without-the-plugin.nothing-on-screen), so the plugin cannot be tested with it")
    else:
        try:
            log("9.nan.shaped-window")
            if alive():
                close_all()
                FW.clear()
            else:
                restart()
            nan_ready(("A",))
            sel = f"address:{FW['A']}"
            setshape(sel, "rect")
            time.sleep(0.4)
            nudge(FW["A"])
            img = shot("90-nan-shaped-before")
            box = box_of(FW["A"])
            n0, t0 = ring(img, box)
            line = [l for l in status().splitlines() if FW["A"] in l]
            rec("9.nan.shaped-window.control", n0 > 500 and bool(line) and "shaped" in line[0],
                f"a shaped window with the plugin's shadow at offset 30 30: {n0} of {t0} px round it are not the background; status: {line[:1]}")
            m0 = hlog_lines()
            said = cfg(NAN)
            nan_in = True
            p2 = watch("9.nan.shaped-window", 4.0, poke=lambda: nudge(FW["A"])) or False
            if p2:
                judge("9.nan.shaped-window.hyprland-alive", p2, what, False)
            else:
                rec("9.nan.shaped-window.hyprland-alive", True, f"{what}: hl.config said {said!r}; getoption: {offset_now()}; Hyprland lived 4 s and a dozen redraws of the window")
                park()
                img = shot("90-nan-shaped-nan")
                crop(img, "90-nan-shaped-nan", box, 1.0, pad=80)
                n1, t1 = ring(img, box)
                rec("9.nan.shaped-window.no-shadow-drawn", n1 == 0, f"{n1} of {t1} px round the window are not the background ({n0} with offset 30 30)")
                g = get(sel)
                r = pix.check_outline(img, g["contours"], box, 1.0, 3, ("A", "I")) if g["contours"] else {"bad": -1, "n": 0}
                rec("9.nan.shaped-window.border-still-on-the-outline", r["n"] > 0 and r["bad"] == 0, f"bad={r['bad']}/{r['n']}")
                errs = plugin_errs(m0)
                rec("9.nan.shaped-window.no-plugin-ERR", not errs, f"plugin ERR lines since the offset was set: {errs[:3]}")
                # a number again: the shadow is back
                cfg('{ decoration = { shadow = { offset = "30 30" } } }')
                time.sleep(0.5)
                nudge(FW["A"])
                park()
                img = shot("90-nan-shaped-after")
                n2, t2 = ring(img, box)
                rec("9.nan.shaped-window.shadow-back-with-a-number", alive() and n2 == n0, f"offset 30 30 again: {n2} of {t2} px round the window are not the background ({n0} before the NaN)")
        except Exception as e:
            print(tb())
            rec("9.nan.shaped-window.exception", False, f"{e!r}")
        ev = death("9.nan.shaped-window")
        if ev:
            p2 = ev
            judge("9.nan.shaped-window.died-later", ev, what, False)

    # ---- 4. a shaped window and an ordinary one together
    what = "a shaped window and an ordinary one on screen, both with shadows, offset = { 0/0, 0 }"
    if by_itself:
        rec("9.nan.shaped-and-ordinary", "NOTE",
            "not run: Hyprland dies of that offset by itself once " + ("shadows are on" if stock["nothing"] else "an ordinary window's shadow is on screen")
            + ", the plugin not loaded, so a shaped window cannot be tested next to an ordinary one")
    elif p2 is not False:
        rec("9.nan.shaped-and-ordinary", "NOT TESTED", "not run: the case before it did not leave a Hyprland to run it in")
    else:
        try:
            log("9.nan.shaped-and-ordinary")
            nan_ready(("A", "O"))
            box = box_of(FW["A"])
            m0 = hlog_lines()
            cfg(NAN)
            ev = watch("9.nan.shaped-and-ordinary", 4.0, poke=lambda: (nudge(FW["A"]), nudge(FW["O"])))
            if ev:
                judge("9.nan.shaped-and-ordinary", ev, what, False)
            else:
                park()
                img = shot("90-nan-both-nan")
                n1, t1 = ring(img, box)
                errs = plugin_errs(m0)
                rec("9.nan.shaped-and-ordinary", n1 == 0 and not errs,
                    f"{what}: Hyprland lived 4 s; {n1} of {t1} px round the shaped window are not the background; plugin ERR lines: {errs[:3]}")
                cfg('{ decoration = { shadow = { offset = "30 30" } } }')
        except Exception as e:
            print(tb())
            rec("9.nan.shaped-and-ordinary.exception", False, f"{e!r}")
        ev = death("9.nan.shaped-and-ordinary")
        if ev:
            judge("9.nan.shaped-and-ordinary.died-later", ev, what, False)

    # ---- a Hyprland with the rig's config for the end's checks
    if not alive():
        start_hypr()
        FW.clear()
    else:
        cfg('{ animations = { enabled = false }, decoration = { shadow = { enabled = false, range = 20, render_power = 3, offset = "0 0" } } }')
        lua('hl.animation({ leaf = "border", enabled = true, speed = 10, bezier = "linear" })')
