# hyprland-plugin/tests/vm/scram.py
# Section scram of the test script (shapes-test.nix joins the parts; the
# helpers are shapes-test.py's, the pixel checks pix.py's): the SCRAM close
# is seamless. Nothing is drawn round or behind a closing window, no box,
# no backdrop, no border or shadow of the real window: only the window's
# own picture (its border and shadow in it, its rounded corners see-through,
# its translucency kept) tearing and folding to a line and a dot over what
# is behind it, and nothing at all left afterwards.
#
# The scene, on workspace 7 at scale 1.6 over the rig's flat grey: a solid
# window behind the right half of the closing one (both floating; their
# classes start with "scram", which the rig floats and does not shape), a
# 3 px green border and a blue shadow offset (10, 14), the same focused or
# not, rounding 20. B0 is a shot of the screen without the closing window,
# W0 one with it. Each case closes a window and takes a shot about every
# 0.1 s through the burst, the collapse, the dot, the afterglow and after,
# and classes each shot by its geometry alone (pix.scram_phase):
#   burst      the picture as tall as the window as drawn: with intensity,
#              static, split and shear 0 the shot is W0, exactly
#   collapse   a band: centred where the fold about the window's centre puts
#              it, as tall as the fold's sy at that time makes it, and only
#              warm glow outside it (no dark box, no border ring, corners)
#   dot        the picture left is a dot on the window's centre
#   afterglow  only the glow, centred there
#   gone       B0
# and checks what the time says too: whole only before collapse_at, folded
# from t 0.85, a dot from t 0.98, B0 from the end of the fade on. A phase no
# shot caught is NOT TESTED. The time of a shot is known to about 0.2 s (a
# lua() call); the checks allow for it.
#
# col.backdrop is magenta in every case (backdrop_alpha its default, 0), so
# no px may go toward magenta (10.<case>.magenta); a positive control sets
# backdrop_alpha 0.92 and must see it (10.backdrop-on.*), col.backdrop read
# back first.
# Cases (10.<case>.*): close() of an opaque window (hl.plugin.scram.close),
# of a translucent one, with the caption on (the plate only in its own
# rectangle and time), the default knobs (the look as shipped), Hyprland's own close (hl.dsp.window.close), the client
# killed (kill -9), an app that exits by itself, and an app that does not
# close (stopped, so the hold runs out): it must look as it did before.
# After each: nothing drawn any more, no error line of the plugin's,
# Hyprland alive, the window gone and the screen B0. close-blur is the close
# of a window at opacity 0.8 with blur on (the window's blur under its copy:
# the burst is still W0, the blue window's edge behind it blurred; W0 must
# differ from the same window shot sharp, or the case says nothing: NOT
# TESTED when Hyprland draws no blur at all, as in this VM so far). Each case starts from
# a screen drawn afresh, so what one leaves is its own. First, a control:
# Hyprland's own close with the effect off, and what it leaves (a NOTE).
import numpy as np

SCRAM_WS = "7"
SC = {}
SC_OPAQUE = "303030"
SC_BEHIND_BG = "3a5a8a"
SC_SHELL = "-e sh -c 'printf \"\\033[?25l\"; exec sleep 100000'"
SC_CLOSING = (260, 180, 500, 320)
SC_BEHIND_BOX = (520, 120, 460, 480)
SC_STRAY = 40  # px of a shot allowed off W0 (rounding at an edge), of some 500000
SC_MAGENTA_STRAY = 16  # px of a shot that may look magenta (see sc_analyse)
SC_KNOBS = ("enabled", "duration", "fade", "hold", "close_at", "intensity", "static", "split", "shear", "collapse", "collapse_at", "caption", "caption_at",
            "caption_blink", "plate_alpha", "backdrop_alpha", "col.backdrop")
SC_BLUR_ON = '{ decoration = { blur = { enabled = true, size = 10, passes = 3, new_optimizations = true, xray = false, ignore_opacity = true } } }'
SC_BLUR_OFF = '{ decoration = { active_opacity = 1.0, inactive_opacity = 1.0, blur = { enabled = false } } }'
SC_BLUR_OPACITY = '{ decoration = { active_opacity = 0.8, inactive_opacity = 0.8 } }'


def sc_foot(app, bg, extra="", shell=SC_SHELL):
    return f"foot -a {app} -o colors-dark.background={bg} {extra} {shell}"


def sc_opt(name):
    j = opt(f"plugin:crit_scram:{name}")
    for k in ("int", "float", "str", "bool"):
        if k in j:
            return j[k]
    return None


def sc_set(**kw):
    # plugin:crit_scram options; a key with a dot as col_backdrop
    parts = []
    for k, v in kw.items():
        k = k.replace("col_", "col.")
        key = f'["{k}"]' if "." in k else k
        parts.append(f"{key} = {lq(v) if isinstance(v, str) else v}")
    return cfg("{ plugin = { crit_scram = { " + ", ".join(parts) + " } } }")


def sc_calm(**kw):
    # the exact cases: the picture only folds, long and slow
    d = dict(duration=5000, fade=2000, hold=1000, close_at=1.0, intensity=0.0, static=0.0, split=0.0, shear=0.0, collapse=1.0,
             collapse_at=SC["def"]["collapse_at"], caption="", col_backdrop="rgb(ff00ff)")
    d.update(kw)
    return sc_set(**d)


def sc_scene_cfg():
    return cfg('{ general = { border_size = 3, col = { active_border = "rgb(00ff00)", inactive_border = "rgb(00ff00)" } }, '
               'decoration = { rounding = 20, active_opacity = 1.0, inactive_opacity = 1.0, dim_inactive = false, blur = { enabled = false }, '
               'shadow = { enabled = true, range = 20, render_power = 3, color = "rgba(0000ffcc)", color_inactive = "rgba(0000ffcc)", offset = "10 14" } }, '
               'misc = { enable_anr_dialog = false } }')


def sc_listen(name, secs):
    # socket2's scram>> lines, each with the VM's clock
    script = ("#!/bin/sh\ntimeout \"$2\" socat -u UNIX-CONNECT:/tmp/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock - | "
              "while IFS= read -r l; do case \"$l\" in scram*) echo \"$(date +%s.%N) $l\";; esac; done > /tmp/$1.log 2>&1\n")
    b = base64.b64encode(script.encode()).decode()
    machine.succeed(f"echo {b} | base64 -d > /tmp/q/listen.sh; chmod 755 /tmp/q/listen.sh; rm -f /tmp/{name}.log")
    machine.execute(f"su - alice -c 'export HYPRLAND_INSTANCE_SIGNATURE={SIG}; nohup /tmp/q/listen.sh {name} {secs} >/dev/null 2>&1 &' >/dev/null 2>&1")
    time.sleep(0.3)


def sc_events(name):
    # [(host time, line)]: the VM's clock taken over to the host's
    h0 = time.time()
    vm = float(machine.succeed("date +%s.%N").strip())
    off = vm - (h0 + time.time()) / 2
    out = []
    for l in machine.execute(f"cat /tmp/{name}.log 2>/dev/null")[1].splitlines():
        p = l.split(" ", 1)
        try:
            out.append((float(p[0]) - off, p[1] if len(p) > 1 else ""))
        except ValueError:
            pass
    return out


def sc_sy(t, ca):
    # the fold's height, as the shader has it (the design keeps it)
    def sm(e0, e1, x):
        k = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
        return k * k * (3 - 2 * k)
    p = min(max(t, 0.0), 1.0)
    c = sm(min(max(ca, 0.05), 1.0), 1.0, p)
    return 1.0 + (0.004 - 1.0) * sm(0.0, 0.55, c)


def sc_shots(tag, secs, gap=0.08):
    # a shot as often as it can for secs: [(time before, time after, name)]
    out, end, i = [], time.time() + secs, 0
    while time.time() < end:
        nm = f"10-{tag}-{i:03d}"
        a = time.time()
        machine.screenshot(fname(nm) + ".png")
        b = time.time()
        out.append((a, b, nm))
        i += 1
        rest = gap - (time.time() - a)
        if rest > 0:
            time.sleep(rest)
    return out


def sc_repaint():
    # the whole screen drawn again (the workspace away and back), so that a
    # case starts from a clean screen and what one leaves is its own
    dsp('hl.dsp.focus({ workspace = "17" })')
    time.sleep(0.5)
    dsp(f'hl.dsp.focus({{ workspace = "{SCRAM_WS}" }})')
    time.sleep(0.6)


def sc_open(tag, extra="", shell=SC_SHELL, before_w0=None):
    # B0 now, the closing window placed and focused, W0 (before_w0 called
    # just before it)
    sc_repaint()
    park()
    b0 = shot(f"10-{tag}-B0")
    addr = spawn(sc_foot("scramfoot", SC_OPAQUE, extra, shell), "scramfoot")
    place(addr, *SC_CLOSING)
    focus(addr)
    park()
    if before_w0:
        before_w0()
    w0 = shot(f"10-{tag}-W0", settle=0.8)
    return addr, b0, w0


def sc_geometry(addr, b0, w0):
    scale = SC["scale"]
    box = box_of(addr)
    surf = pix.hypr_box(box, scale)
    bw = pix._rnd(3 * scale)
    win = (surf[0] - bw, surf[1] - bw, surf[2] + bw, surf[3] + bw)
    drawn = pix.drawn_box(b0, w0)
    g = {"box": box, "surf": surf, "win": win, "centre": ((win[0] + win[2]) / 2, (win[1] + win[3]) / 2), "drawn": drawn}
    if drawn:
        g["reg"] = (drawn[0] - 8, drawn[1] - 8, drawn[2] + 8, drawn[3] + 8)
        # the picture's rows as the band will have them: rows of W0 that
        # differ from B0 over at least 30 % of the window's width
        fr = pix.scram_frame(w0, b0, g["reg"])
        rows = np.nonzero(fr["diff"].sum(axis=1) >= 0.3 * (win[2] - win[0]))[0]
        g["rows"] = (int(rows.min()) + g["reg"][1], int(rows.max()) + g["reg"][1] + 1) if len(rows) else (drawn[1], drawn[3])
    return g


def sc_analyse(tag, frames, b0, w0, g, t0, t1, D, fade, exact=True, plate=False, probe=False, until=None, after_back=None, empty_ok=False):
    """Judge every shot; record one check a kind. t0, t1: the host times
    the effect started between; D, fade in s; until: effect time past which
    the phase checks stop (the refuse case); after_back: effect time from
    which the shot must be W0 again; empty_ok: a close Hyprland told the
    plugin of after the fact, where the window's picture may already be
    empty (a client that takes its buffer away before it goes, as foot
    does): the burst may then be B0, nothing, instead of W0."""
    pic_seen = {"W0": 0, "B0": 0, "frame": 0, "neither": 0}
    hollow_seen = [0, 0]  # burst shots with the content gone, of all
    hollow_last = False  # the last of them so
    calm_ref = None  # the last calm shot before the caption lights
    fo, fo_keep, fo_content = pix.frame_only(b0, w0, g["reg"], (0x30, 0x30, 0x30)) if empty_ok else (None, None, None)
    ca = float(SC["def"]["collapse_at"])
    cap_at = float(SC["def"]["caption_at"])
    reg, win, centre = g["reg"], g["win"], g["centre"]
    ww, dh = win[2] - win[0], g["drawn"][3] - g["drawn"][1]
    top, bot = g["rows"]
    res = {k: [] for k in ("outside", "burst", "corners", "whole-late", "no-dot", "collapse", "dot", "gone", "magenta", "plate", "back")}
    seq = []
    for sb, se, nm in frames:
        img = Image.open(OUT / f"{fname(nm)}.png").convert("RGB")
        lo = (sb - t1 - 0.15) if t1 is not None else None  # effect time, s
        hi = (se - t0) if t0 is not None else None
        if until is not None and hi is not None and hi > until:  # may be past it
            if after_back is not None and lo >= after_back:
                r = pix.same_as(img, w0, reg)
                res["back"].append((nm, r["n"] <= SC_STRAY, f"{r['n']} px differ from W0 {r['examples'][:3]}"))
            continue
        fr = pix.scram_frame(img, b0, reg)
        ph = pix.scram_phase(fr, dh, ww)
        seq.append((nm, ph, None if lo is None else round(lo / D, 3), None if hi is None else round(hi / D, 3)))
        res["outside"].append((nm, fr["outside"] == 0, f"{fr['outside']} px outside the window as drawn differ from B0"))
        # col.backdrop is magenta in every case; a few px at an edge may
        # look it (the picture's own blue shadow burnt, a split fringe over
        # it), a backdrop is the whole box
        m = pix.backdrop_px(img, b0, reg, ref2=w0)
        res["magenta"].append((nm, m["magenta"] <= SC_MAGENTA_STRAY, f"{m['magenta']} px toward col.backdrop (magenta) {m['examples'][:3]}"))
        if hi is not None and hi / D < ca - 0.01 and exact:
            if plate and lo / D > cap_at + 0.01:
                # against the last calm shot before it, so that only the
                # plate differs (a picture that is not W0 is .burst's)
                p = pix.plate_of(img, calm_ref or w0, reg, win)
                res["plate"].append((nm, pix.plate_ok(p), f"plate {p}" + ("" if calm_ref else " (against W0)")))
            elif plate and hi / D >= cap_at - 0.01:
                pass  # it may be lighting up
            else:
                calm_ref = img
                r = pix.same_as(img, w0, reg)
                ok = r["n"] <= SC_STRAY
                if empty_ok:
                    # the picture as it was (W0), none (B0), or the frame
                    # round nothing: the border and shadow, the content gone
                    kind = "W0" if ok else None
                    if not ok:
                        rb = pix.same_as(img, b0, reg)
                        rf = pix.same_as(img, fo, reg, mask=fo_keep)
                        kind = "B0" if rb["n"] <= SC_STRAY else "frame" if rf["n"] <= SC_STRAY else None
                    ok = kind is not None
                    pic_seen[kind or "neither"] += 1
                    rh = pix.same_as(img, b0, reg, mask=fo_content)
                    hollow_last = rh["n"] <= max(SC_STRAY, 0.002 * rh["of"])
                    hollow_seen[0] += hollow_last
                    hollow_seen[1] += 1
                res["burst"].append((nm, ok, f"{r['n']} px differ from W0, in {r['box']}: {r['examples'][:4]}" + ("" if not empty_ok or ok else f"; {rb['n']} from B0; {rf['n']} from the frame round nothing")))
                cs = 18
                cm = np.zeros((reg[3] - reg[1], reg[2] - reg[0]), bool)
                for (x, y) in ((win[0], win[1]), (win[2] - cs, win[1]), (win[0], win[3] - cs), (win[2] - cs, win[3] - cs)):
                    cm[y - reg[1]:y - reg[1] + cs, x - reg[0]:x - reg[0] + cs] = True
                # something dark where there was the window or what is
                # behind (the shadow drawn otherwise is .burst's): opaque
                # corners, a box
                rc = pix.darker_px(img, b0, w0, reg, mask=cm)
                res["corners"].append((nm, rc["n"] == 0, f"{rc['n']} of the corners' {rc['of']} px darker than both W0 and B0: {rc['examples'][:3]}"))
        if plate and lo is not None and lo / D > ca + 0.02:
            a = pix.rgb_array(img.crop(reg))
            red = int(((a[..., 0] >= 150) & (a[..., 1] <= 100) & (a[..., 2] <= 100)).sum())
            res["plate"].append((nm, red == 0, f"{red} plate-red px after collapse_at"))
        if lo is not None and lo / D >= 0.85:
            res["whole-late"].append((nm, ph != "burst", f"phase {ph} at t {lo / D:.2f}..{hi / D:.2f}: the picture still whole"))
        if lo is not None and lo / D >= 0.98:
            res["no-dot"].append((nm, ph not in ("burst", "collapse"), f"phase {ph} at t {lo / D:.2f}..{hi / D:.2f}"))
        if exact and ph == "collapse" and lo is not None:
            s_hi, s_lo = sc_sy(max(lo, 0) / D, ca), sc_sy(hi / D, ca)
            mid = (top + bot) / 2
            crange = (centre[1] + s_lo * (mid - centre[1]), centre[1] + s_hi * (mid - centre[1]))
            hr = (s_lo * (bot - top) - 6, s_hi * (bot - top) + 6)
            # the frame round nothing folds as a frame: its band is from its
            # top to its bottom
            ok, d = pix.judge_collapse(fr, ww, (min(crange), max(crange)), hr, hollow=empty_ok and hollow_last)
            res["collapse"].append((nm, ok, f"t {lo / D:.2f}..{hi / D:.2f}: {d}"))
        if exact and ph in ("dot", "afterglow"):
            ok, d = pix.judge_dot(fr, centre, late=lo is not None and lo / D >= 1.02)
            res["dot"].append((nm, ok, f"{ph}: {d}"))
        if until is None and lo is not None and lo >= D + fade + 0.3:
            r = pix.same_as(img, b0, (0, 0, img.size[0], img.size[1]))
            res["gone"].append((nm, r["n"] == 0, f"{r['n']} px differ from B0 at {lo:.2f} s, in {r['box']}: {r['examples'][:3]}"))
    for k, rows in res.items():
        if not rows:
            continue
        bad = [r for r in rows if not r[1]]
        rec(f"10.{tag}.{k}", not bad, f"{len(rows) - len(bad)} of {len(rows)} shots right" + (f"; wrong: {[(n, d[:400]) for n, _, d in bad[:4]]}" if bad else f"; e.g. {rows[len(rows) // 2][2][:300]}"))
    phases = [p for _, p, _, _ in seq]
    if probe:
        rec(f"10.{tag}.phases", "NOTE", f"phases shot by shot (name, phase, t from, t to): {seq}"[:3000])
        return seq
    if empty_ok:
        rec(f"10.{tag}.picture", "NOTE", f"shots of the burst that were W0 (the window's picture), B0 (no picture: the window was empty when Hyprland said it closed), the frame round nothing (its border and shadow, the content gone), neither: {pic_seen}; with the content gone (B0 there): {hollow_seen[0]} of {hollow_seen[1]}")
    # an effect with no picture starts as B0: leading gone shots don't count
    lead = 0
    while lead < len(phases) and phases[lead] == "gone":
        lead += 1
    rank = [pix.PHASE_RANK[p] for p in phases[lead:]]
    rec(f"10.{tag}.phase-order", all(a <= b for a, b in zip(rank, rank[1:])), f"phases shot by shot (name, phase, t from, t to): {seq}"[:3000])
    for p in ("burst", "collapse", "dot", "afterglow", "gone"):
        if p not in phases:
            rec(f"10.{tag}.phase-{p}", "NOT TESTED", f"no shot was classed {p}: {sorted(set(phases))}")
    return seq


def sc_end(tag, addr, b0, m0):
    tti, hist = wait_idle(SC["idle"])
    errs = plugin_errs(m0)
    up = alive()
    gone = up and client(addr) is None
    park()
    img = shot(f"10-{tag}-after")
    r = pix.same_as(img, b0, (0, 0, img.size[0], img.size[1]))
    rec(f"10.{tag}.end", up and gone and not errs and tti is not None and r["n"] == 0,
        f"alive {up}; the window gone {gone}; quiet from {tti} s ({hist}); plugin ERR lines {errs[:3]}; the screen after: {r['n']} px differ from B0 in {r['box']} {r['examples'][:3]}")
    ensure_up(f"10.{tag}")


def sc_close_case(tag, how, extra="", exact=True, plate=False, probe=False, knobs=None, before_w0=None):
    log(f"10.{tag}")
    m0 = hlog_lines()
    if probe:
        sc_set(**knobs)
    else:
        sc_calm(**(knobs or {}))
    D, fade = SC_D(), SC_FADE()
    shell = SC_SHELL if how != "exits" else "-e sh -c 'printf \"\\033[?25l\"; exec sleep 8'"
    spawned = time.time()
    addr, b0, w0 = sc_open(tag, extra, shell, before_w0)
    g = sc_geometry(addr, b0, w0)
    rec(f"10.{tag}.scene", g["drawn"] is not None and g["drawn"][0] < g["win"][0] and g["drawn"][3] > g["win"][3],
        f"window {g['box']} (device {g['surf']}, with its border {g['win']}), drawn with its shadow {g.get('drawn')}, rows {g.get('rows')}")
    if g["drawn"] is None:
        return
    sc_listen(f"ev-{tag}", 40)
    pid = client(addr)["pid"]
    t0 = time.time()
    said = "ok"
    if how == "close":
        said = lua(f'hl.plugin.scram.close("address:{addr}")')
    elif how == "dsp":
        said = dsp(f'hl.dsp.window.close({{ window = "address:{addr}" }})')
    elif how == "kill":
        machine.execute(f"kill -9 {pid}")
    t1 = time.time()
    if said != "ok":
        rec(f"10.{tag}.trigger", False, f"the close said {said!r}")
    if how == "exits":
        time.sleep(max(0.0, spawned + 7.0 - time.time()))
        frames = sc_shots(tag, 13.0)
    else:
        frames = sc_shots(tag, D + fade + 1.6)
    ev = [e for e in sc_events(f"ev-{tag}") if e[1].startswith("scram>>")]
    if how == "exits":
        t0 = t1 = None
    if ev:
        e = ev[0][0]
        t0 = e - 0.12 if t0 is None else max(t0, e - 0.12)
        t1 = e + 0.12 if t1 is None else min(t1, e + 0.12)
        if t1 < t0:
            t0, t1 = e - 0.12, e + 0.12
    rec(f"10.{tag}.effect-played", "NOTE" if how in ("kill", "exits") else bool(ev),
        f"scram>> events {[l for _, l in ev]}" + ("" if ev else " (none: a plain close; every shot must then be W0 or B0)"))
    sc_analyse(tag, frames, b0, w0, g, t0, t1, D, fade, exact=exact, plate=plate, probe=probe, empty_ok=how in ("dsp", "kill", "exits"))
    sc_end(tag, addr, b0, m0)


def SC_D():
    return float(sc_opt("duration")) / 1000.0


def SC_FADE():
    return float(sc_opt("fade")) / 1000.0


def sc_refuse():
    # an app that does not close (stopped: the close waits in its socket):
    # the burst, the hold, the fade, and then the window as it was
    tag = "refuse"
    log(f"10.{tag}")
    m0 = hlog_lines()
    sc_calm(duration=1500, hold=1000, fade=500)
    D, fade, hold = 1.5, 0.5, 1.0
    addr, b0, w0 = sc_open(tag)
    g = sc_geometry(addr, b0, w0)
    if g["drawn"] is None:
        rec(f"10.{tag}.scene", False, "W0 does not differ from B0")
        return
    pid = client(addr)["pid"]
    machine.execute(f"kill -STOP {pid}")
    t0 = time.time()
    lua(f'hl.plugin.scram.close("address:{addr}")')
    t1 = time.time()
    frames = sc_shots(tag, D + hold + fade + 1.5)
    still = client(addr) is not None
    sc_analyse(tag, frames, b0, w0, g, t0, t1, D, fade, until=D + hold - 0.05, after_back=D + hold + fade + 0.3)
    park()
    img = shot(f"10-{tag}-held-out")
    r = pix.same_as(img, w0, g["reg"])
    rec(f"10.{tag}.looks-as-before", still and r["n"] <= SC_STRAY,
        f"the window still open {still}; after the hold and the fade: {r['n']} px differ from W0 in {r['box']} {r['examples'][:4]}")
    # let it go: the close it was sent is read now, and it closes (a fresh
    # effect over where it was)
    machine.execute(f"kill -CONT {pid}")
    time.sleep(D + fade + 1.5)
    sc_end(tag, addr, b0, m0)


def sc_backdrop_on():
    # the positive control of 10.*.magenta: backdrop_alpha set, the dead
    # screen (col.backdrop, magenta) must be seen over the box as the
    # picture folds away
    tag = "backdrop-on"
    log(f"10.{tag}")
    m0 = hlog_lines()
    sc_calm(backdrop_alpha=0.92)
    cb = sc_opt("col.backdrop")
    rec(f"10.{tag}.col-backdrop", isinstance(cb, (int, float)) and (int(cb) & 0xffffff) == 0xff00ff,
        f"plugin:crit_scram:col.backdrop reads {cb!r} once set to rgb(ff00ff); backdrop_alpha {sc_opt('backdrop_alpha')!r}")
    D = SC_D()
    addr, b0, w0 = sc_open(tag)
    g = sc_geometry(addr, b0, w0)
    if g["drawn"] is None:
        rec(f"10.{tag}.scene", False, "W0 does not differ from B0")
        sc_set(backdrop_alpha=0)
        return
    t0 = time.time()
    lua(f'hl.plugin.scram.close("address:{addr}")')
    t1 = time.time()
    frames = sc_shots(tag, D + SC_FADE() + 1.0)
    dr = g["drawn"]
    area = (dr[2] - dr[0]) * (dr[3] - dr[1])
    best, seen = 0, []
    for sb, se, nm in frames:
        lo, hi = sb - t1 - 0.15, se - t0
        if lo / D < 0.65 or hi / D > 0.97:  # folded, not yet a dot
            continue
        img = Image.open(OUT / f"{fname(nm)}.png").convert("RGB")
        m = pix.backdrop_px(img, b0, g["reg"], ref2=w0)
        best = max(best, m["magenta"])
        seen.append((nm, round(lo / D, 2), m["magenta"]))
    rec(f"10.{tag}.magenta", bool(seen) and best >= 0.25 * area,
        f"most px toward col.backdrop in a folded shot {best} of the drawn box's {area} (at least a quarter wanted); shots {seen[:8]}")
    sc_set(backdrop_alpha=0)
    sc_end(tag, addr, b0, m0)


def sc_control():
    # Hyprland's own close, the effect off: what it leaves by itself (a NOTE,
    # not the plugin's doing either way; with the effect on, nothing may be
    # left whatever this says)
    tag = "control-plain"
    log(f"10.{tag}")
    m0 = hlog_lines()
    sc_set(enabled=0)
    addr, b0, w0 = sc_open(tag)
    dsp(f'hl.dsp.window.close({{ window = "address:{addr}" }})')
    frames = sc_shots(tag, 1.5)
    time.sleep(1.0)
    park()
    img = shot(f"10-{tag}-after")
    r = pix.same_as(img, b0, (0, 0, img.size[0], img.size[1]))
    gone = client(addr) is None
    errs = plugin_errs(m0)
    sc_set(enabled=1)
    rec(f"10.{tag}", "NOTE", f"crit_scram enabled 0, hl.dsp.window.close: the window gone {gone}; {len(frames)} shots; after: {r['n']} px differ from B0 in {r['box']} {r['examples'][:3]}; plugin ERR lines {errs[:3]}")


def sec_scram():
    log("section 10: the SCRAM close is seamless (no box, no backdrop, no border or shadow round or behind the closing window; nothing left)")
    SC.clear()
    SC["ws0"] = str(monitor()["activeWorkspace"]["id"])
    SC["scale0"] = monitor()["scale"]
    SC["def"] = {k: sc_opt(k) for k in SC_KNOBS}
    log(f"crit_scram options as found: {SC['def']}")
    SC["scale"] = set_scale(1.6)
    m00 = hlog_lines()
    dsp(f'hl.dsp.focus({{ workspace = "{SCRAM_WS}" }})')
    time.sleep(0.6)
    ce = sc_scene_cfg()
    rec("10.config", ce == "ok", f"the scene's config: {ce}")
    behind = spawn(sc_foot("scrambehind", SC_BEHIND_BG), "scrambehind")
    place(behind, *SC_BEHIND_BOX)
    park()
    time.sleep(1.0)
    base = [frames_in(1.0)[0] for _ in range(3)]
    SC["idle"] = max(base) + 2
    B0 = shot("10-B0")
    try:
        sc_control()
    except Exception as e:
        print(tb())
        rec("10.control-plain.exception", False, f"{e!r}")
        ensure_up("10.control-plain")
    cases = (
        ("close-opaque", "close", "", {}),
        ("close-translucent", "close", "-o colors-dark.alpha=0.5", {}),
        ("dsp-close", "dsp", "", {}),
        ("kill", "kill", "", {}),
        ("exits", "exits", "", {}),
    )
    for tag, how, extra, kn in cases:
        try:
            sc_close_case(tag, how, extra, knobs=kn)
        except Exception as e:
            print(tb())
            rec(f"10.{tag}.exception", False, f"{e!r}")
            ensure_up(f"10.{tag}")
    try:
        # the window at opacity 0.8 (as a desktop's opacity rules make
        # it), shot sharp, then with blur on: W0
        rec("10.close-blur.opacity", cfg(SC_BLUR_OPACITY) == "ok", "active and inactive opacity 0.8")
        info = {}

        def blur_on():
            info["sharp"] = shot("10-close-blur-sharp", settle=0.8)
            info["cfg"] = cfg(SC_BLUR_ON)
            info["opts"] = {k: opt(f"decoration:blur:{k}").get("bool", opt(f"decoration:blur:{k}").get("int")) for k in ("enabled", "size", "passes", "new_optimizations", "xray", "ignore_opacity")}
            info["w0"] = OUT / f"{fname('10-close-blur-W0')}.png"
        sc_close_case("close-blur", "close", "", before_w0=blur_on)
        rec("10.close-blur.config", info.get("cfg") == "ok", f"blur on: {info.get('cfg')}; {info.get('opts')}")
        # the case means something only if W0 is blurred: it must differ
        # from the same window shot just before with blur off
        if "sharp" in info and info["w0"].exists():
            r = pix.same_as(Image.open(info["w0"]).convert("RGB"), info["sharp"], (0, 0, 10000, 10000))
            # none at all: Hyprland draws no blur here (so far, in this VM,
            # it has not), and the case cannot tell the blur put back
            rec("10.close-blur.blurred", "NOT TESTED" if r["n"] == 0 else r["n"] > 500,
                f"{r['n']} px of W0 differ from the same window unblurred, in {r['box']} {r['examples'][:3]}"
                + ("; Hyprland drew no blur, so close-blur's other checks say nothing about the blur" if r["n"] == 0 else ""))
        else:
            rec("10.close-blur.blurred", "NOT TESTED", f"no W0 or no sharp shot: {sorted(info)}")
    finally:
        cfg(SC_BLUR_OFF)
    try:
        sc_backdrop_on()
    except Exception as e:
        print(tb())
        rec("10.backdrop-on.exception", False, f"{e!r}")
        ensure_up("10.backdrop-on")
        sc_set(backdrop_alpha=0)
    try:
        sc_close_case("caption", "close", "", plate=True, knobs=dict(caption="SCRAM", caption_blink=0))
    except Exception as e:
        print(tb())
        rec("10.caption.exception", False, f"{e!r}")
        ensure_up("10.caption")
    try:
        # the default look (every knob as the plugin has it, backdrop_alpha
        # its default 0 again after backdrop-on), long, and col.backdrop magenta
        kd = {k: SC["def"][k] for k in ("intensity", "static", "split", "shear", "collapse", "collapse_at", "caption", "caption_at", "caption_blink", "plate_alpha")}
        kd.update(duration=5000, fade=2000, hold=1000, close_at=1.0, col_backdrop="rgb(ff00ff)")
        sc_close_case("probe-backdrop", "close", "", exact=False, probe=True, knobs=kd)
    except Exception as e:
        print(tb())
        rec("10.probe-backdrop.exception", False, f"{e!r}")
        ensure_up("10.probe-backdrop")
    try:
        sc_refuse()
    except Exception as e:
        print(tb())
        rec("10.refuse.exception", False, f"{e!r}")
        ensure_up("10.refuse")

    # the end: the screen as it was, nothing drawn, no error, alive
    tti, hist = wait_idle(SC["idle"])
    park()
    img = shot("10-end")
    r = pix.same_as(img, B0, (0, 0, img.size[0], img.size[1]))
    errs = plugin_errs(m00)
    rec("10.end", alive() and not errs and tti is not None and r["n"] == 0,
        f"alive {alive()}; quiet from {tti} s; plugin ERR lines {errs[:3]}; the last shot against B0: {r['n']} px differ in {r['box']} {r['examples'][:3]}")
    # leave it as found: the windows closed (plainly: no effect left
    # running into the next section), the options back
    sc_set(enabled=0)
    for c in clients():
        if c["class"].startswith("scram"):
            machine.execute(f"kill -CONT {c['pid']}; kill -9 {c['pid']}")
    time.sleep(1.0)
    restore = {}
    for k, v in SC["def"].items():
        if v is not None and not k.startswith("col."):
            restore[k] = v
    back = (sc_set(**restore), sc_set(col_backdrop=0))
    log(f"crit_scram options put back: {back}")
    cfg('{ general = { border_size = 3, col = { active_border = "rgb(00ff00)", inactive_border = "rgb(ff0000)" } }, '
        'decoration = { rounding = 0, shadow = { enabled = false }, blur = { enabled = false } }, misc = { enable_anr_dialog = true } }')
    set_scale(SC["scale0"])
    dsp(f'hl.dsp.focus({{ workspace = "{SC["ws0"]}" }})')
    time.sleep(0.5)
