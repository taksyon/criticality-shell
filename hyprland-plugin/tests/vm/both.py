# hyprland-plugin/tests/vm/both.py
# Sections load and shapes of the test script (plugin-test.nix joins the
# parts; the helpers are helpers.py's): the shell's plugin and hyprshapes in
# one Hyprland, loaded by criticality.lua as a user's config does it, and
# hyprshapes driven by the very strings the shell sends (services/Hypr.qml,
# through shell_lua.py). How shapes are drawn is hyprshapes' own suite's to
# prove; here is only what the two and the shell do together.

SHELL = json.loads(machine.succeed(f"cat {SHELL_LUA}"))
OUTLINE = "poly:10 10,-24 10,-10 24,-10 -10,18 -10,10 -18"  # as components/WindowShape.qml writes a plate's


def case(name, fn):
    # one case: what goes wrong in it is its own, and the next still runs
    log(f"case {name}")
    try:
        fn()
    except Exception as e:
        print(tb())
        rec(f"{name}.exception", False, f"{e!r}")
    ensure_up(name)


def send(key, addr="", spec=""):
    # an eval of the shell's: what hyprctl answers ("ok", or the error)
    return lua(SHELL[key].replace("@ADDRESS@", addr).replace("@SPEC@", spec))


def line_of(addr):
    # a window's line of hyprshapes' status()
    return next((l for l in status().splitlines() if l.startswith(addr) or addr in l), "")


def outline_ok(name, addr):
    # the border on the window's outline, by the px: (ok, detail)
    park()
    scale = monitor()["scale"]
    g, b = get(f"address:{addr}"), box_of(addr)
    img = shot(name)
    crop(img, name, b, scale)
    if not g["contours"]:
        return False, f"no outline: {g['why']}"
    r = pix.check_outline(img, g["contours"], b, scale, 3, ("A", "I"))
    return r["n"] > 0 and r["bad"] == 0, f"border bad={r['bad']}/{r['n']} round {g['spec']}"


def close_and_see(tag, addr):
    # closed as the shell and the user's key do it: (gone, the SCRAM played)
    sc_listen(f"ev-{tag}", 8)
    said = lua(f'require("criticality").close("address:{addr}")')
    for _ in range(20):
        if client(addr) is None:
            break
        time.sleep(0.25)
    time.sleep(1.2)
    ev = [l for _, l in sc_events(f"ev-{tag}") if l.startswith("scram>>")]
    return client(addr) is None, any(addr[2:] in l for l in ev), f"close said {said!r}; scram events {ev}"


# ---------------------------------------------------------------- 1. load
def sec_load():
    names, said = plugins()
    rec("1.both-loaded", names == ["criticality-scram", "hyprshapes"], f"{names}; {said}")
    # each once, and at rest: a plugin asked for only while it is not there
    # would be loaded and unloaded in turn for ever
    rec("1.settled", START["settled"] and len(said) == 2, f"at rest {START['settled']}; the config read {reads()} times; {said}")
    rec("1.no-config-errors", START["errors"] == "", START["errors"][:300])
    rec("1.no-notifications", not notes(), f"{notes()}")
    rec("1.the-lua-functions", lua("assert(hl.plugin.scram.close and hl.plugin.hyprshapes.set and not hl.plugin.shape)") == "ok", "hl.plugin.scram, hl.plugin.hyprshapes, no hl.plugin.shape")
    st = status()
    rec("1.status", "enabled=1" in st and "input=0" in st and "hook out" in st, st.strip().replace("\n", " | ")[:400])
    n0 = reads()
    rest, errs = reload()
    names, again = plugins()
    rec("1.reload", rest and errs == "" and names == ["criticality-scram", "hyprshapes"] and again == said and reads() == n0 + 1,
        f"at rest {rest}; errors {errs[:300]!r}; {names}; loads and unloads {again}; the config read {reads() - n0} times more")
    rec("1.no-ERR-in-log", not plugin_errs(), f"{plugin_errs()[:4]}")


# ---------------------------------------------------------------- 2. shapes
def shapes_rule():
    # crit.shaped_rule in the config, no word from the shell yet
    foot = spawn(FOOT, "foot")
    S["foot"] = foot
    place(foot, 100, 100, 400, 300)
    focus(foot)
    l = line_of(foot)
    rec("2.rule.shaped", '"rect cut:14" from rule shaped' in l and "builtin_border=hidden" in l, l)
    ok, d = outline_ok("20-rule", foot)
    rec("2.rule.outline", ok, d)


def shapes_shell_options():
    said = send("probe")
    rec("2.shell.probe", said == "ok", said)
    said = send("options")
    st = status()
    rec("2.shell.options", said == "ok" and "input=1" in st and "on_tiled=1" in st and "hook in" in st, f"{said!r}: " + st.replace("\n", " | ")[:300])


def shapes_plate():
    # a plate window: the outline and the tag, then both taken back
    p = spawn("quickshell -p /etc/plate/shell.qml > /tmp/plate.log 2>&1", "org.quickshell", title="Plate")
    S["plate"] = p
    place(p, 620, 100, 400, 300)
    focus(p)
    before = line_of(p)
    said = send("set", p, OUTLINE)
    time.sleep(0.4)
    l = line_of(p)
    rec("2.plate.shaped", before == "" and said == "ok" and "from set() shaped" in l and "builtin_border=hidden" in l, f"{said!r}: {l}")
    ok, d = outline_ok("21-plate", p)
    rec("2.plate.outline", ok, d)
    tags = client(p).get("tags")
    rest, errs = reload()  # the shape is the plugin's to keep, the rule for the tag is made again
    l = line_of(p)
    rec("2.plate.after-a-reload", rest and errs == "" and "from set() shaped" in l and "builtin_border=hidden" in l, f"tags {tags}; errors {errs[:200]!r}; {l}")
    st = status()
    rec("2.plate.input-is-off-after-a-reload", "input=0" in st and "hook out" in st, st.splitlines()[0] if st else "")
    send("options")
    said = send("clear", p)
    time.sleep(0.4)
    l = line_of(p)
    park()
    b, scale = box_of(p), monitor()["scale"]
    img = shot("22-plate-cleared")
    cnt = pix.count_classes(img, (b[0] * scale - 8, b[1] * scale - 8, (b[0] + b[2]) * scale + 8, (b[1] + b[3]) * scale + 8))
    # Hyprland's own border round the box again: 3 px at 1.6 round 1400 px
    rec("2.plate.cleared", said == "ok" and "shaped" not in l and cnt.get("A", 0) + cnt.get("I", 0) > 5000, f"{said!r}: {l!r}; border px {cnt}")


def shapes_darkroom():
    # the rule setup() makes for the darkroom, over a window that logs its input
    b = spawn(wev("wevB"), "wev")
    S["B"] = b
    place(b, 100, 450, 700, 280)
    d = spawn("quickshell -p /etc/darkroom/shell.qml > /tmp/darkroom.log 2>&1", "org.quickshell", title="Exposure")
    time.sleep(1.5)
    place(d, 200, 440, 400, 300)
    focus(d)
    l = line_of(d)
    rec("2.darkroom.rule", '"input nodraw" from rule shaped' in l and "nodraw" in l and "builtin_border=hidden" in l, l)
    x, y, w, h = box_of(d)
    cursor(x + 200, y + 150)
    over = active()
    n = wev_count("wevB", "button")
    cursor(x + 30, y + 40)
    corner = active()
    alice("ydotool click 0xC0")
    time.sleep(0.4)
    n = wev_count("wevB", "button") - n
    shot("23-darkroom")
    rec("2.darkroom.corner-passes", over == d and corner == b and n >= 2, f"on a plate active={over} (the darkroom {d}); in the empty corner active={corner} (below {b}), which got {n} button events")
    focus(d)
    gone, played, det = close_and_see("darkroom", d)
    rec("2.darkroom.closes-plainly", gone and not played, det)
    machine.execute("pkill -f 'quickshell -p /etc/darkroom' || true")


def shapes_focus_leave():
    # the shell's plugin asks after hyprshapes' window: an empty part of the
    # focused window's shape is not the desktop, outside its box is
    a = spawn(wev("wevA"), "wev")
    place(a, 700, 420, 400, 300)
    rec("2.leave.set", setshape(f"address:{a}", "cross:40%,40%")[0], line_of(a))
    said = cfg("{ plugin = { crit_focus = { float_leave = 1 } } }")
    try:
        dsp(f'hl.dsp.window.move({{ workspace = "3", follow = false, window = "address:{S["B"]}" }})')
        focus(a)
        cursor(900, 570)
        focus(a)
        cursor(900, 560)
        cursor(1080, 440)  # its top right corner, over the desktop
        time.sleep(0.4)
        corner = active()
        cursor(1140, 440)  # out of its box
        time.sleep(0.4)
        out = active()
        rec("2.leave.corner-keeps", said == "ok" and corner == a, f"active={corner} (the window {a})")
        rec("2.leave.out-of-the-box-lets-go", out != a, f"active={out}")
        # control: with the pointer not passing, the corner is the window's
        # own; back over it Hyprland focuses it again
        cursor(900, 570)
        rec("2.leave.back-over-it", active() == a, f"active={active()}")
    finally:
        cfg("{ plugin = { crit_focus = { float_leave = 0 } } }")
    gone, played, det = close_and_see("cross", a)
    rec("2.leave.shaped-by-set-closes-plainly", gone and not played, det)


def shapes_scram():
    # which closes play the SCRAM: not a window drawn in its shape, but one
    # that is a rectangle, if only for now
    dsp('hl.dsp.focus({ workspace = "4" })')
    time.sleep(0.4)
    try:
        f = spawn(FOOT, "foot")
        place(f, 300, 200, 400, 300)
        gone, played, det = close_and_see("shaped", f)
        rec("2.scram.not-for-a-shape", gone and not played, det)
        w = spawn(wev("wevC"), "wev")
        place(w, 300, 200, 400, 300)
        gone, played, det = close_and_see("plain", w)
        rec("2.scram.for-a-rectangle", gone and played, det)
        for key, want in (("options", False), ("untiled", True)):
            send(key)
            f = spawn(FOOT, "foot")
            dsp(f'hl.dsp.window.float({{ action = "unset", window = "address:{f}" }})')
            time.sleep(0.6)
            l = line_of(f)
            gone, played, det = close_and_see(key, f)
            rec(f"2.scram.tiled-{'rectangle' if want else 'shape'}", gone and played == want and ("not shaped: tiled" in l) == want, f"{l}; {det}")
        # its shape was taken back; only a window on screen plays it
        p = S["plate"]
        dsp('hl.dsp.focus({ workspace = "1" })')
        time.sleep(0.4)
        gone, played, det = close_and_see("plate", p)
        rec("2.scram.for-a-plate-cleared", gone and played, det)
    finally:
        send("options")
        dsp('hl.dsp.focus({ workspace = "1" })')
        time.sleep(0.4)
        machine.execute("pkill -f 'quickshell -p' || true")


def room_closing(tag):
    # a shaped window with clear room beside its plate, over stripes, with
    # blur on and a fade slow enough to be seen in: what the room shows open,
    # and half way through the close, against the stripes alone
    # (live, fading: pix.same_as of the room; faded: px of the plate still up)
    cfg(SC_BLUR_ON)
    cfg("{ animations = { enabled = true } }")
    lua('hl.animation({ leaf = "windowsOut", enabled = true, speed = 40, bezier = "linear", style = "popin 99%" }); '
        'hl.animation({ leaf = "fadeOut", enabled = true, speed = 40, bezier = "linear" })')
    try:
        under = spawn("quickshell -p /etc/stripes/shell.qml > /tmp/stripes.log 2>&1", "org.quickshell", title="Stripes")
        place(under, 100, 100, 800, 500)
        r = spawn("quickshell -p /etc/room/shell.qml > /tmp/room.log 2>&1", "org.quickshell", title="Room")
        place(r, 250, 200, 500, 300)
        focus(r)
        said = setshape(f"address:{r}", "poly:150 0,350 0,350 300,150 300 nodraw")
        park()
        time.sleep(1)
        scale = monitor()["scale"]
        px = lambda x0, y0, x1, y1: tuple(int(v * scale) for v in (x0, y0, x1, y1))
        room, plate = px(270, 220, 380, 480), px(420, 220, 580, 480)
        live = shot(f"{tag}-open")
        dsp(f'hl.dsp.window.close({{ window = "address:{r}" }})')
        fading = shot(f"{tag}-fading", settle=1.0)
        after = shot(f"{tag}-after", settle=5.0)
        return said, pix.same_as(live, after, room), pix.same_as(fading, after, room), pix.same_as(fading, after, plate)["n"]
    finally:
        # (nothing of it left over the windows the cases after it look at)
        for c in clients():
            if c["title"] in ("Room", "Stripes"):
                machine.execute(f"kill -9 {c['pid']}")
        lua('hl.animation({ leaf = "windowsOut", enabled = false }); hl.animation({ leaf = "fadeOut", enabled = false })')
        cfg("{ animations = { enabled = false } }")
        cfg(SC_BLUR_OFF)
        time.sleep(1)


def shapes_blur():
    # Hyprland blurs the whole box of a window that fades out; with the
    # shell's plugin the empty part of a shape stays as it was
    said, live, fading, up = room_closing("25-room")
    rec("2.blur.open-is-clear", said[0] and live["n"] == 0, f"{said}; {live}")
    rec("2.blur.closing-is-clear", up > 1000 and fading["n"] == 0, f"{fading}; the plate still up on {up} px")


def shapes_unload():
    # hyprshapes out from under a shaped window, the pass-through in: the
    # shell's plugin and every eval of the shell's go on, and the config
    # read without it (as at login) has no error
    foot = S["foot"]
    if not client(foot):
        foot = S["foot"] = spawn(FOOT, "foot")
        place(foot, 100, 100, 400, 300)
    alice(f"hyprctl plugin unload {SHAPES}", check=False)
    rest, errs = settled(), config_errors()
    names, _ = plugins()
    rec("2.unload.hyprshapes-alone", rest and errs == "" and names == ["criticality-scram"], f"at rest {rest}; errors {errs[:300]!r}; {names}")
    said = [send("options"), send("set", foot, OUTLINE), send("clear", foot)]
    probe = send("probe")
    rec("2.unload.the-shells-evals", said == ["ok"] * 3 and "no shape" in probe and not notes(), f"{said}; the probe {probe[:120]!r}; notifications {notes()}")
    f = spawn(FOOT, "foot")
    place(f, 600, 400, 300, 200)
    gone, played, det = close_and_see("unloaded", f)
    rec("2.unload.scram-for-every-window", gone and played, det)
    alice(f"hyprctl plugin unload {PLUGIN}", check=False)
    rest, errs = settled(), config_errors()
    names, _ = plugins()
    rec("2.unload.both", rest and errs == "" and names == [], f"at rest {rest}; errors {errs[:300]!r}; {names}")
    # back, hyprshapes first this time, then alone with the shell's evals
    alice(f"hyprctl plugin load {SHAPES}", check=False)
    rest, errs = settled(), config_errors()
    names, _ = plugins()
    send("options")
    l = line_of(foot)
    rec("2.load.hyprshapes-alone", rest and errs == "" and names == ["hyprshapes"] and "from rule shaped" in l, f"errors {errs[:300]!r}; {names}; {l}")
    f = spawn(FOOT, "foot")
    place(f, 600, 400, 300, 200)
    gone, _, det = close_and_see("noscram", f)
    rec("2.load.closes-without-the-shells", gone, det)
    # what shapes_blur's check is there to find: without the shell's plugin
    # the room goes blurred. Where it does not, this Hyprland draws no blur
    # and that check has said nothing
    said, live, fading, up = room_closing("26-room-alone")
    rec("2.blur.control", True if up > 1000 and fading["n"] > 1000 else "NOT TESTED", f"open {live['n']} px differ; closing {fading}; the plate still up on {up} px")
    alice(f"hyprctl plugin load {PLUGIN}", check=False)
    rest, errs = settled(), config_errors()
    names, _ = plugins()
    rec("2.load.both-again", rest and errs == "" and names == ["criticality-scram", "hyprshapes"], f"errors {errs[:300]!r}; {names}")
    send("options")
    ok, d = outline_ok("24-loaded-again", foot)
    rec("2.load.outline", ok, d)


def sec_shapes():
    m0 = hlog_lines()
    for name, fn in (("rule", shapes_rule), ("shell", shapes_shell_options), ("plate", shapes_plate), ("darkroom", shapes_darkroom),
                     ("leave", shapes_focus_leave), ("scram", shapes_scram), ("blur", shapes_blur), ("unload", shapes_unload)):
        case(f"2.{name}", fn)
    rec("2.no-ERR-in-log", not plugin_errs(m0), f"{plugin_errs(m0)[:4]}")
    # the next section's screen is its own, and the pointer nobody's
    close_all()
    lua('hl.config({ plugin = { hyprshapes = { input = 0, on_tiled = 0 } } })')
