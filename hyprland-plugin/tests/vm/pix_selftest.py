# hyprland-plugin/tests/vm/pix_selftest.py
# The pixel checks of pix.py tried on synthetic pictures: each check passes
# a picture that is right and fails one with the fault it is there to find
# (a soft border row, a hollow shadow, a shadow under the window, a corner
# rounded the wrong way; for the SCRAM close a 0.92 dark box, opaque
# corners, a border ring left, a magenta backdrop, a glow off centre). No VM, no compositor:
#   python3 pix_selftest.py [DIR]     (Pillow and numpy; DIR: keep the pictures)
# Exit status 1 if a check misjudges. shapes-test.py runs the same cases
# first thing inside the VM run.
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pix  # noqa: E402

BG = (128, 128, 128)
GREEN = (0, 255, 0)
FOOT = (36, 36, 36)
WEV = (0, 0, 200)


def _window(a, box, t, content, border=GREEN):
    """A window on the px grid: content in its device box (x0, y0, x1, y1),
    a border t px wide outside it."""
    x0, y0, x1, y1 = box
    a[y0 - t:y1 + t, x0 - t:x1 + t] = border
    a[y0:y1, x0:x1] = content


def case_outline():
    """The first self-test: a cut-corner outline with a band exactly
    round(bw * scale) wide outside it."""
    scale, bw = 1.6, 3
    box = (100.0, 100.0, 400.0, 300.0)
    x, y, w, h = box
    c = 14
    cont = [[(x + c, y), (x + w - c, y), (x + w, y + c), (x + w, y + h - c), (x + w - c, y + h), (x + c, y + h), (x, y + h - c), (x, y + c)]]
    thick = round(bw * scale)
    X0, Y0 = int(x * scale) - 20, int(y * scale) - 20
    X1, Y1 = int((x + w) * scale) + 20, int((y + h) * scale) + 20
    a = np.full((750, 1000, 3), 128, np.uint8)
    dc = [[(px * scale, py * scale) for (px, py) in cont[0]]]
    S = pix.sdf(dc, X0, Y0, X1 - X0, Y1 - Y0)
    blk = a[Y0:Y1, X0:X1]
    blk[S <= 0] = (0, 0, 255)
    blk[(S > 0) & (S <= thick)] = GREEN
    img = Image.fromarray(a)
    r = pix.check_outline(img, cont, box, scale, bw, ("A",))
    nb = pix.check_no_rect_border(img, cont, box, scale, bw)
    j = pix.check_joins(img, cont, box, scale, bw, ("A",))
    ok = r["n"] > 0 and r["bad"] == 0 and nb["bad"] == 0 and j["n"] > 0 and j["bad"] == 0
    return ok, f"outline samples {r['n']} bad {r['bad']}; no-rect-border bad {nb['bad']}; joins judged {j['n']} bad {j['bad']}", img


def case_borders():
    """compare_borders: equal borders pass; a soft outer row at 67%, a band
    one px too wide, a tinted first row inside and a faint column a
    fraction of a px out all fail. (The check this replaces compared colour
    classes, and 67% green is still 'green'.)"""
    scale, bw, t = 1.6, 3, 5
    bs, bp = (100, 100, 300, 200), (500, 100, 300, 200)
    A, B = pix.hypr_box(bs, scale), pix.hypr_box(bp, scale)

    def picture(fault=None):
        a = np.full((600, 1400, 3), 128, np.uint8)
        _window(a, A, t, FOOT)
        _window(a, B, t, WEV)
        x0, y0, x1, y1 = A
        if fault == "soft":
            a[y0 - t, x0 - t:x1 + t] = tuple(round(0.67 * g + 0.33 * b) for g, b in zip(GREEN, BG))
        elif fault == "wide":
            a[y0 - t - 1, x0 - t:x1 + t] = GREEN
        elif fault == "seam":
            a[y0, x0:x1] = tuple(round(0.9 * f + 0.1 * g) for f, g in zip(FOOT, GREEN))
        elif fault == "shift":
            a[y0 - t:y1 + t, x0 - t - 1] = tuple(round(0.3 * g + 0.7 * b) for g, b in zip(GREEN, BG))
        return Image.fromarray(a)
    good = pix.compare_borders(picture(), bs, bp, scale, bw)
    out = [("equal", pix.borders_equal(good), good["diff"], good["seam"], good["band_rows"])]
    ok = pix.borders_equal(good)
    for fault in ("soft", "wide", "seam", "shift"):
        img = picture(fault)
        r = pix.compare_borders(img, bs, bp, scale, bw)
        caught = not pix.borders_equal(r)
        ok = ok and caught
        out.append((fault, "caught" if caught else "MISSED", r["diff"], r["seam"], r["band_rows"]))
    # the soft row is border-coloured to the old class check
    soft_class = pix.classify(tuple(round(0.67 * g + 0.33 * b) for g, b in zip(GREEN, BG)))
    return ok and soft_class == "A", f"(case, verdict, ring px differing, seam px, band rows plugin/Hyprland): {out}; a 67% row classifies as {soft_class!r}", picture("soft")


def _shadow_picture(dc, thick, rng, off, power, size, fault=None, colour=(0, 0, 0), calpha=1.0, linear=False, stale=None):
    """A see-through shaped window with its border and shadow on the grey.
    The shadow in `colour` at alpha `calpha`, blended as Hyprland's shader
    does (`linear`) or plainly; `stale`: another colour everywhere outside
    the outline's box grown by the border and 2 px (a shadow left in the
    old colour after a focus change, but for the strip the border's own
    damage redrew)."""
    W, H = size
    a = np.full((H, W, 3), 128.0)
    S = pix.sdf(dc, 0, 0, W, H)
    O = pix.sdf([[(x + off[0], y + off[1]) for (x, y) in c] for c in dc], 0, 0, W, H)
    e = O - thick
    if fault == "wide":
        rng = rng + 4
    alpha = np.clip((rng - np.maximum(e, 0)) / rng, 0, 1) ** power
    alpha[e >= rng] = 0
    if fault == "hollow":
        # what the bug drew: only a band round the moved outline
        alpha[np.abs(O) > thick + rng + 2] = 0
    own = np.clip(0.5 + S, 0, 1)
    if fault != "under":
        alpha = alpha * own

    def blend(col):
        if linear:
            return pix.hypr_shadow_rgb(col, calpha * alpha, (128, 128, 128))
        al = (calpha * alpha)[:, :, None]
        return a * (1 - al) + np.array(col, float)[None, None, :] * al
    shaded = blend(colour)
    if stale is not None:
        xs = [p[0] for c in dc for p in c]
        ys = [p[1] for c in dc for p in c]
        yy, xx = np.mgrid[0:H, 0:W]
        g = thick + 2
        outside = (xx < min(xs) - g) | (xx >= max(xs) + g) | (yy < min(ys) - g) | (yy >= max(ys) + g)
        shaded = np.where(outside[:, :, None], blend(stale), shaded)
    a = shaded
    band = np.clip(0.5 - (S - thick), 0, 1) * np.clip(0.5 + S, 0, 1)
    a = a * (1 - band[:, :, None]) + np.array(GREEN, float)[None, None, :] * band[:, :, None]
    return Image.fromarray(np.rint(a).astype(np.uint8))


def case_shadow():
    """shadow_of_shape: a shadow drawn by the formula passes at any offset;
    a hollow one, one drawn under the see-through window, and one with too
    wide a falloff fail."""
    n = 96
    ell = [[(300 + 160 * math.cos(2 * math.pi * k / n), 250 + 110 * math.sin(2 * math.pi * k / n)) for k in range(n)]]
    cross = [[(240, 140), (360, 140), (360, 200), (460, 200), (460, 300), (360, 300), (360, 360), (240, 360), (240, 300), (140, 300), (140, 200), (240, 200)]]
    out, ok, keep = [], True, None
    for name, dc in (("ellipse", ell), ("cross", cross)):
        for (thick, rng, off, power) in ((5, 6.4, (48, 48), 1), (5, 32, (-19.2, 32), 3), (0, 32, (0, 0), 1), (3, 4, (30, 30), 1)):
            img = _shadow_picture(dc, thick, rng, off, power, (640, 520))
            r = pix.shadow_of_shape(img, dc, thick, rng, off, power)
            good = pix.shadow_ok(r, solid_min=100 if max(abs(off[0]), abs(off[1])) > 20 else 0)
            ok = ok and good
            out.append((name, off, rng, "ok" if good else f"WRONG {r}"))
        thick, rng, off, power = 5, 6.4, (48, 48), 1
        for fault, key in (("hollow", "hollow"), ("under", "under_bad"), ("wide", "beyond_bad")):
            img = _shadow_picture(dc, thick, rng, off, power, (640, 520), fault)
            r = pix.shadow_of_shape(img, dc, thick, rng, off, power)
            caught = r[key] > 0 and not pix.shadow_ok(r)
            ok = ok and caught
            out.append((name, fault, "caught" if caught else "MISSED", r[key]))
            if fault == "hollow" and name == "ellipse":
                keep = img
    return ok, f"{out}", keep


def case_shadow_colour():
    """shadow_of_shape with a colour: a shadow blended as Hyprland's shader
    does it (premultiplied in linear light) passes; the same shadow blended
    plainly (rgb * alpha, far fainter) fails, and so does one left partly
    in another colour after a focus change."""
    n = 96
    ell = [[(300 + 160 * math.cos(2 * math.pi * k / n), 250 + 110 * math.sin(2 * math.pi * k / n)) for k in range(n)]]
    cross = [[(240, 140), (360, 140), (360, 200), (460, 200), (460, 300), (360, 300), (360, 360), (240, 360), (240, 300), (140, 300), (140, 200), (240, 200)]]
    thick, rng, off, size = 3, 20, (30, 30), (640, 520)
    out, ok, keep = [], True, None
    for name, dc in (("ellipse", ell), ("cross", cross)):
        for col, al, power in (((255, 0, 0), 128 / 255, 1), ((64, 128, 255), 16 / 255, 3), ((26, 26, 26), 238 / 255, 3), ((255, 255, 255), 96 / 255, 1)):
            kw = dict(shadow=col, alpha=al, linear=True, near=2)
            r = pix.shadow_of_shape(_shadow_picture(dc, thick, rng, off, power, size, colour=col, calpha=al, linear=True), dc, thick, rng, off, power, **kw)
            good = pix.shadow_ok(r, solid_min=100)
            plain = _shadow_picture(dc, thick, rng, off, power, size, colour=col, calpha=al, linear=False)
            q = pix.shadow_of_shape(plain, dc, thick, rng, off, power, **kw)
            caught = q["hollow"] > 0 and not pix.shadow_ok(q)
            ok = ok and good and caught
            out.append((name, col, round(al, 3), r["solid_rgb"], "ok" if good else f"WRONG {r}", "plain blend caught" if caught else "plain blend MISSED", q["hollow"]))
            if name == "ellipse" and col == (255, 0, 0):
                keep = plain
        # opaque red where blue was: only the strip by the outline is red
        red, blue = (255, 0, 0), (0, 0, 255)
        img = _shadow_picture(dc, thick, rng, off, 1, size, colour=red, linear=True, stale=blue)
        r = pix.shadow_of_shape(img, dc, thick, rng, off, 1, shadow=red, linear=True, near=2)
        fresh = pix.shadow_of_shape(_shadow_picture(dc, thick, rng, off, 1, size, colour=red, linear=True), dc, thick, rng, off, 1, shadow=red, linear=True, near=2)
        caught = r["hollow"] > 100 and not pix.shadow_ok(r) and pix.shadow_ok(fresh, solid_min=100)
        ok = ok and caught
        out.append((name, "stale colour", "caught" if caught else "MISSED", r["hollow"], r["solid_n"]))
    return ok, f"{out}", keep


def case_shadow_vs_hyprland():
    """shadow_vs_hyprland: Hyprland's shadow (square corners) beside the
    plugin's (round the border's round corners) pass; a hollow one fails,
    and so does one that is darker than Hyprland's past a corner."""
    scale, bw, t = 1.0, 3, 3
    bs, bp = (100, 100, 300, 200), (700, 100, 300, 200)
    out, ok, keep = [], True, None

    def picture(rng, off, fault=None):
        Wd, Hd = 1300, 520
        a = np.full((Hd, Wd, 3), 128.0)
        yy, xx = np.mgrid[0:Hd, 0:Wd]
        cx, cy = xx + 0.5, yy + 0.5
        for (x, y, w, h), kind in ((bs, "plugin"), (bp, "hyprland")):
            rect = [[(x, y), (x + w, y), (x + w, y + h), (x, y + h)]]
            if kind == "plugin":
                O = pix.sdf([[(px + off[0], py + off[1]) for (px, py) in rect[0]]], 0, 0, Wd, Hd)
                e = O - t
                if fault == "hollow":
                    e = np.where(O < -(t + rng + 2), rng, e)
                if fault == "dark-corner":
                    e = e - 6
            else:
                # the box grown by the border, square corners
                gx0, gy0, gx1, gy1 = x - t + off[0], y - t + off[1], x + w + t + off[0], y + h + t + off[1]
                ddx = np.maximum(np.maximum(gx0 - cx, cx - gx1), 0)
                ddy = np.maximum(np.maximum(gy0 - cy, cy - gy1), 0)
                inside = np.minimum(np.minimum(cx - gx0, gx1 - cx), np.minimum(cy - gy0, gy1 - cy))
                e = np.where((ddx > 0) | (ddy > 0), np.hypot(ddx, ddy), -inside)
            alpha = np.clip((rng - np.maximum(e, 0)) / rng, 0, 1)
            alpha[e >= rng] = 0
            a = a * (1 - alpha[:, :, None])
        a = np.rint(a).astype(np.uint8)
        _window(a, pix.hypr_box(bs, scale), t, FOOT)
        _window(a, pix.hypr_box(bp, scale), t, WEV)
        return Image.fromarray(a)
    for rng, off in ((4, (30, 30)), (20, (-12, 20)), (20, (0, 0))):
        r = pix.shadow_vs_hyprland(picture(rng, off), bs, bp, scale, bw, rng, off, tol=2)
        good = r["same_size"] and r["straight_n"] > 0 and r["straight_bad"] == 0 and r["diag_darker"] == 0
        ok = ok and good
        out.append((rng, off, "ok" if good else f"WRONG {r}", r["straight_max"], r["diag_max"]))
    for fault, key in (("hollow", "straight_bad"), ("dark-corner", "diag_darker")):
        img = picture(4, (30, 30), fault)
        r = pix.shadow_vs_hyprland(img, bs, bp, scale, bw, 4, (30, 30), tol=2)
        caught = r[key] > 0
        ok = ok and caught
        out.append((fault, "caught" if caught else "MISSED", r[key]))
        if fault == "hollow":
            keep = img
    return ok, f"{out}", keep


def case_round_corners():
    """round_corners: a square's arcs are quarter circles of the radius; a
    triangle's stay inside it, touch its edges at right angles to the
    radius, and get smaller only where the radius does not fit."""
    out, ok = [], True
    sq = pix.round_corners([(0, 0), (100, 0), (100, 80), (0, 80)], 10)
    good = all(abs(c["rho"] - 10) < 1e-9 and abs(c["t"] - 10) < 1e-9 and c["fits"] for c in sq) and abs(sq[0]["centre"][0] - 10) < 1e-9 and abs(sq[0]["centre"][1] - 10) < 1e-9
    ok = ok and good
    out.append(("square", good))
    tri = [(200, 0), (400, 300), (0, 300)]
    for radius, fits in ((30, True), (500, False)):
        cs = pix.round_corners(tri, radius)
        good = len(cs) == 3
        for c in cs:
            good = good and (c["fits"] == fits) and (abs(c["rho"] - radius) < 1e-9 if fits else c["rho"] < radius)
            for p, d in ((c["p1"], (c["v"][0] - c["p1"][0], c["v"][1] - c["p1"][1])), (c["p2"], (c["p2"][0] - c["v"][0], c["p2"][1] - c["v"][1]))):
                rx, ry = p[0] - c["centre"][0], p[1] - c["centre"][1]
                good = good and abs(math.hypot(rx, ry) - c["rho"]) < 1e-6 and abs(rx * d[0] + ry * d[1]) < 1e-6
            for (P, n) in pix.arc_points(c, 7):
                inside = pix.point_in([tri], P[0], P[1]) or pix.outline_dist([tri], P[0], P[1]) < 1e-6
                # the normal points out of the shape: half a px along it from the tip is outside
                good = good and inside and not pix.point_in([tri], c["v"][0] + n[0] * 0.5, c["v"][1] + n[1] * 0.5)
        ok = ok and good
        out.append((f"triangle round:{radius}", good, [round(c["rho"], 2) for c in cs]))
    # the formula the bug had (rho = t * tan(turn / 2)) gives another circle
    c = pix.round_corners(tri, 30)[0]
    wrong_rho = c["t"] * math.tan(c["turn"] / 2)
    out.append(("the old radius for the same corner", round(wrong_rho, 2)))
    ok = ok and abs(wrong_rho - c["rho"]) > 5
    return ok, f"{out}", None


def case_sdf():
    """sdf agrees with the point-by-point functions."""
    cont = [[(10, 10), (90, 10), (90, 70), (50, 40), (10, 70)], [(30, 20), (30, 30), (40, 30), (40, 20)]]
    S = pix.sdf(cont, 0, 0, 100, 80)
    worst = 0.0
    for (x, y) in ((5, 5), (50, 20), (50, 60), (35, 25), (89, 69), (11, 11), (70, 45)):
        d = pix.outline_dist(cont, x + 0.5, y + 0.5)
        want = -d if pix.point_in(cont, x + 0.5, y + 0.5) else d
        worst = max(worst, abs(float(S[y, x]) - want))
    return worst < 1e-9, f"largest difference at 7 points {worst:.2e}", None


# ---------------------------------------------------------------- SCRAM
SC_BEHIND = (58, 90, 138)  # the solid window behind half of the box
SC_WIN = (36, 36, 36)      # the closing window's own colour
SC_SHADOW = (0, 0, 255)
AMBER = (255, 255, 114)    # min(col.glow * 1.6, 1)


def _rr(X, Y, x0, y0, x1, y1, r):
    """signed distance to a rounded rectangle"""
    cx, cy, hw, hh = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2, (y1 - y0) / 2
    qx, qy = np.abs(X - cx) - (hw - r), np.abs(Y - cy) - (hh - r)
    return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r


def _scram_scene():
    """A synthetic close, device px: B0 (grey, a solid window behind the
    right half) and W0 (the closing window over it: dark, a 5 px green
    border, 32 px rounded corners that show what is behind, a blue shadow
    offset (16, 22)), as float arrays; and the geometry."""
    H, W = 700, 900
    X, Y = np.meshgrid(np.arange(W) + 0.5, np.arange(H) + 0.5)
    b0 = np.full((H, W, 3), 128.0)
    b0[100:600, 450:800] = SC_BEHIND
    surf, wb = (200, 200, 600, 456), (195, 195, 605, 461)
    sh = _rr(X, Y, wb[0] + 16, wb[1] + 22, wb[2] + 16, wb[3] + 22, 37)
    a_sh = (0.6 * np.clip(1 - np.maximum(sh, 0) / 32, 0, 1))[..., None]
    cov = np.clip(0.5 - _rr(X, Y, *wb, 37), 0, 1)[..., None]
    inner = np.clip(0.5 - _rr(X, Y, *surf, 32), 0, 1)[..., None]
    w0 = b0 * (1 - a_sh) + np.array(SC_SHADOW, float) * a_sh
    w0 = w0 * (1 - cov) + np.array(SC_WIN, float) * inner + np.array(GREEN, float) * (cov - inner)
    corners = (cov[..., 0] == 0) & (X > wb[0]) & (X < wb[2]) & (Y > wb[1]) & (Y < wb[3])
    ring = (cov[..., 0] - inner[..., 0]) > 0.5
    drawn = (wb[0], wb[1], wb[2] + 16 + 32, wb[3] + 22 + 32)
    return {"b0": b0, "w0": w0, "surf": surf, "wb": wb, "corners": corners, "ring": ring, "drawn": drawn, "X": X, "Y": Y,
            "centre": ((wb[0] + wb[2]) / 2, (wb[1] + wb[3]) / 2)}


def _img(a):
    return Image.fromarray(np.clip(np.rint(a), 0, 255).astype(np.uint8))


def _glow(a, g):
    return a * (1 - g[..., None]) + np.array(AMBER, float) * g[..., None]


def _sc_collapse(sc, half=3):
    """B0 with the band (burnt picture, rows centre +- half, the drawn box's
    width) and the trace's glow round it"""
    cx, cy = sc["centre"]
    a = sc["b0"].copy()
    d = np.abs(sc["Y"] - cy)
    x0, x1 = sc["drawn"][0], sc["drawn"][2]
    inx = (sc["X"] > x0) & (sc["X"] < x1)
    a = _glow(a, np.where(inx & (d > half), np.exp(-(d - half) / 3) * 0.8, 0))
    a[inx & (d <= half)] = (196, 152, 89)
    return a


def _sc_dot(sc, core=True, at=None):
    cx, cy = at or sc["centre"]
    r = np.hypot(sc["X"] - cx, sc["Y"] - cy)
    a = _glow(sc["b0"].copy(), np.clip(np.exp(-r / 13), 0, 1))
    if core:
        a[(np.abs(sc["X"] - cx) < 2) & (np.abs(sc["Y"] - cy) < 2)] = (196, 152, 89)
    return a


def _sc_fault(sc, a, fault, keep_band=None):
    a = a.copy()
    x0, y0, x1, y1 = sc["wb"]
    box = (sc["X"] > x0) & (sc["X"] < x1) & (sc["Y"] > y0) & (sc["Y"] < y1)
    if keep_band is not None:
        box &= np.abs(sc["Y"] - sc["centre"][1]) > keep_band
    if fault == "dark-box":
        a[box] = a[box] * 0.08 + 0.92 * np.array((3, 3, 3), float)
    elif fault == "opaque-corners":
        a[sc["corners"]] = (0, 0, 0)
    elif fault == "ring-left":
        a[sc["ring"]] = GREEN
    elif fault == "ring-gone":
        a[sc["ring"]] = sc["b0"][sc["ring"]]
    elif fault == "magenta-box":
        a[box] = a[box] * 0.08 + 0.92 * np.array((255, 0, 255), float)
    return a


def case_scram_warm():
    """warm_mask: amber glow from 3 % to full over the grey and over the
    window behind is warm; a 0.92 dark box, a green border ring, a magenta
    backdrop, static (lighter grey) and a red fringe are not."""
    out, ok = [], True
    for bg in ((128, 128, 128), SC_BEHIND):
        b = np.full((1, 1, 3), bg, float)
        for g in (0.03, 0.1, 0.3, 0.6, 1.0):
            s = np.rint(_glow(b, np.full((1, 1), g)))
            w = bool(pix.warm_mask(s.astype(int), b.astype(int))[0, 0])
            ok = ok and w
            out.append((bg, g, "warm" if w else "MISSED"))
        for name, col, al in (("dark-box", (3, 3, 3), 0.92), ("ring", GREEN, 1.0), ("magenta", (255, 0, 255), 0.92), ("static", (255, 255, 255), 0.4), ("fringe", (255, 71, 77), 1.0)):
            s = np.rint(b * (1 - al) + np.array(col, float) * al)
            w = bool(pix.warm_mask(s.astype(int), b.astype(int))[0, 0])
            ok = ok and not w
            out.append((bg, name, "caught" if not w else "TAKEN FOR GLOW"))
    return ok, f"{out}", None


def case_scram_burst():
    """same_as against W0, the burst of a calm close: W0 itself passes; a
    0.92 dark box, opaque corners, and the border ring gone (a picture
    inside the border only, the window already unmapped) fail."""
    sc = _scram_scene()
    B0, W0 = _img(sc["b0"]), _img(sc["w0"])
    reg = pix.drawn_box(B0, W0)
    reg = (reg[0] - 8, reg[1] - 8, reg[2] + 8, reg[3] + 8)
    r = pix.same_as(W0, W0, reg)
    out, ok = [("right", r["n"])], r["n"] == 0
    keep = None
    for fault in ("dark-box", "opaque-corners", "ring-gone"):
        img = _img(_sc_fault(sc, sc["w0"], fault))
        q = pix.same_as(img, W0, reg)
        ok = ok and q["n"] > 50
        out.append((fault, "caught" if q["n"] > 50 else "MISSED", q["n"]))
        keep = keep or (img if fault == "opaque-corners" else None)
    return ok, f"drawn box {reg}; {out}", keep


def case_scram_collapse():
    """judge_collapse (scram_frame, scram_phase, band_of, outside_band) on a
    shot of the collapse: a band centred on the window, as tall as the fold
    makes it, with only warm glow round it passes; a 0.92 dark box round the
    band, opaque corners, a border ring left, and the band off the window's
    centre fail."""
    sc = _scram_scene()
    B0, W0 = _img(sc["b0"]), _img(sc["w0"])
    reg = pix.drawn_box(B0, W0)
    reg = (reg[0] - 8, reg[1] - 8, reg[2] + 8, reg[3] + 8)
    dh, ww = reg[3] - reg[1] - 16, sc["wb"][2] - sc["wb"][0]

    def judge(a):
        fr = pix.scram_frame(_img(a), B0, reg)
        ph = pix.scram_phase(fr, dh, ww)
        good, d = pix.judge_collapse(fr, ww, (sc["centre"][1], sc["centre"][1]), (4, 12))
        return good and ph == "collapse", (ph, d)

    right = _sc_collapse(sc)
    g, why = judge(right)
    out, ok = [("right", g, why)], g
    keep = None
    for fault in ("dark-box", "opaque-corners", "ring-left"):
        a = _sc_fault(sc, right, fault, keep_band=12)
        g, why = judge(a)
        ok = ok and not g
        out.append((fault, "caught" if not g else "MISSED", why))
        keep = keep or (_img(a) if fault == "ring-left" else None)
    sc2 = dict(sc, centre=(sc["centre"][0], sc["centre"][1] + 14))
    g, why = judge(_sc_collapse(sc2))
    ok = ok and not g
    out.append(("band off the window's centre", "caught" if not g else "MISSED", why))
    return ok, f"{out}", keep


def case_scram_phases():
    """scram_phase by geometry: W0, the band, the dot, the afterglow and B0
    are burst, collapse, dot, afterglow and gone; a 0.92 dark box at the dot
    is not a dot; a dark dot left after the glow is not gone; warm_centre
    finds the dot on the window's centre and one 20 px off as off;
    judge_dot passes the dot and fails it off centre, with opaque corners
    and with a border ring left."""
    sc = _scram_scene()
    B0, W0 = _img(sc["b0"]), _img(sc["w0"])
    reg = pix.drawn_box(B0, W0)
    reg = (reg[0] - 8, reg[1] - 8, reg[2] + 8, reg[3] + 8)
    dh, ww = reg[3] - reg[1] - 16, sc["wb"][2] - sc["wb"][0]
    ph = lambda a: pix.scram_phase(pix.scram_frame(_img(a), B0, reg), dh, ww)
    want = [("W0", sc["w0"], "burst"), ("band", _sc_collapse(sc), "collapse"), ("dot", _sc_dot(sc), "dot"),
            ("afterglow", _sc_dot(sc, core=False), "afterglow"), ("B0", sc["b0"], "gone")]
    out, ok = [], True
    for name, a, w in want:
        got = ph(a)
        ok = ok and got == w
        out.append((name, got, "ok" if got == w else f"WRONG, want {w}"))
    got = ph(_sc_fault(sc, _sc_dot(sc), "dark-box", keep_band=6))
    ok = ok and got not in ("dot", "afterglow")
    out.append(("dark box at the dot", got, "caught" if got not in ("dot", "afterglow") else "MISSED"))
    for name, a, want_ok in (("judge_dot: the dot", _sc_dot(sc), True), ("judge_dot: the dot 20 px off", _sc_dot(sc, at=(sc["centre"][0] + 20, sc["centre"][1])), False),
                             ("judge_dot: opaque corners with it", _sc_fault(sc, _sc_dot(sc), "opaque-corners"), False),
                             ("judge_dot: a border ring left", _sc_fault(sc, _sc_dot(sc), "ring-left"), False)):
        g, d = pix.judge_dot(pix.scram_frame(_img(a), B0, reg), sc["centre"])
        ok = ok and g == want_ok
        out.append((name, "ok" if g == want_ok else "WRONG", d["why"]))
    left = sc["b0"].copy()
    cx, cy = sc["centre"]
    left[int(cy) - 1:int(cy) + 2, int(cx) - 1:int(cx) + 1] = (3, 3, 3)
    got = ph(left)
    ok = ok and got != "gone"
    out.append(("a dark dot left", got, "caught" if got != "gone" else "MISSED"))
    c0 = pix.warm_centre(pix.scram_frame(_img(_sc_dot(sc)), B0, reg))
    c1 = pix.warm_centre(pix.scram_frame(_img(_sc_dot(sc, at=(cx + 20, cy))), B0, reg))
    good = c0 and abs(c0[0] - cx) <= 1 and abs(c0[1] - cy) <= 1 and c1 and abs(c1[0] - cx) > 15
    ok = ok and bool(good)
    out.append(("warm_centre", c0, c1, "ok" if good else "WRONG"))
    return ok, f"{out}", None


def case_scram_backdrop():
    """backdrop_px: the band with red and teal fringes and the warm glow has
    no magenta and no dark px; a 0.92 magenta backdrop and a 0.92 dark box
    round the band are found, and a 0.4 magenta one over the window behind;
    the window's own dark picture over a green border behind, its blue
    shadow burning violet in the fold and its green border moved are not
    magenta (against B0 alone, and against B0 and W0)."""
    sc = _scram_scene()
    B0 = _img(sc["b0"])
    a = _sc_collapse(sc)
    cy = int(sc["centre"][1])
    a[cy - 3:cy + 4, 190:194] = (255, 71, 77)
    a[cy - 3:cy + 4, 622:626] = (79, 217, 196)
    reg = (150, 150, 700, 560)
    r = pix.backdrop_px(_img(a), B0, reg)
    out, ok = [("right", r["magenta"], r["dark"])], r["magenta"] == 0 and r["dark"] == 0
    for fault, key in (("magenta-box", "magenta"), ("dark-box", "dark")):
        q = pix.backdrop_px(_img(_sc_fault(sc, a, fault, keep_band=6)), B0, reg, ref2=_img(sc["w0"]))
        ok = ok and q[key] > 1000
        out.append((fault, "caught" if q[key] > 1000 else "MISSED", q["magenta"], q["dark"]))
    light = sc["b0"].copy()
    light[100:600, 450:800] = light[100:600, 450:800] * 0.6 + 0.4 * np.array((255, 0, 255), float)
    q = pix.backdrop_px(_img(light), B0, reg, ref2=_img(sc["w0"]))
    ok = ok and q["magenta"] > 1000
    out.append(("0.4 magenta over the window behind", "caught" if q["magenta"] > 1000 else "MISSED", q["magenta"]))
    # the window's own px where B0 and W0 both differ: its dark picture over
    # a green border behind (red and blue up, green down, to B0 alone), its
    # blue shadow burnt violet over the window behind, its border moved
    b1 = sc["b0"].copy()
    b1[100:600, 445:450] = GREEN
    w1 = sc["w0"].copy()
    w1[195:461, 445:450] = sc["w0"][195:461, 445:450]
    s1 = w1.copy()
    s1[470:480, 460:600] = (84, 69, 232)
    s1[300:310, 300:310] = (17, 227, 17)
    for name, img in (("W0 over a green border", w1), ("its shadow burnt violet, a border moved", s1)):
        alone = pix.backdrop_px(_img(img), _img(b1), reg)
        both = pix.backdrop_px(_img(img), _img(b1), reg, ref2=_img(sc["w0"]))
        good = alone["magenta"] == 0 and both["magenta"] == 0
        ok = ok and good
        out.append((name, "B0 alone", alone["magenta"], "B0 and W0", both["magenta"], "ok" if good else "WRONG"))
    return ok, f"{out}", None


def case_scram_mix():
    """darker_px: W0, B0, W0's shadow drawn lighter and its blue clamped
    (one channel off) are no fault; a 0.92 dark box and opaque corners are.
    frame_only: a frame round nothing (W0's border and shadow, the content
    B0) matches it, W0 and a dark box do not."""
    sc = _scram_scene()
    B0, W0 = _img(sc["b0"]), _img(sc["w0"])
    reg = pix.drawn_box(B0, W0)
    reg = (reg[0] - 8, reg[1] - 8, reg[2] + 8, reg[3] + 8)
    shadow = (sc["corners"] | (sc["Y"] > 461))[..., None]
    lighter = sc["b0"] + 0.4 * (sc["w0"] - sc["b0"])
    clamped = sc["w0"].copy()
    clamped[..., 2] = sc["b0"][..., 2] + 0.3 * (sc["w0"][..., 2] - sc["b0"][..., 2])
    out, ok = [], True
    for name, a, want in (("W0", sc["w0"], 0), ("B0", sc["b0"], 0), ("the shadow lighter", np.where(shadow, lighter, sc["w0"]), 0),
                          ("the shadow's blue clamped", np.where(shadow, clamped, sc["w0"]), 0),
                          ("dark-box", _sc_fault(sc, sc["w0"], "dark-box"), 1), ("opaque-corners", _sc_fault(sc, sc["w0"], "opaque-corners"), 1)):
        r = pix.darker_px(_img(a), B0, W0, reg)
        good = (r["n"] == 0) if not want else (r["n"] > 50)
        ok = ok and good
        out.append((name, r["n"], "ok" if good else "WRONG"))
    # (a ring left is W0's own ring, a mix there: .collapse finds it)
    frame = np.where((np.abs(sc["w0"] - np.array(SC_WIN, float)).max(axis=2) <= 3)[..., None], sc["b0"], sc["w0"])
    F, keep, cm = pix.frame_only(B0, W0, reg, SC_WIN)
    for name, a, want in (("frame round nothing", frame, True), ("W0", sc["w0"], False), ("dark-box", _sc_fault(sc, frame, "dark-box"), False)):
        r = pix.same_as(_img(a), F, reg, mask=keep)
        good = (r["n"] <= 40) == want
        ok = ok and good
        out.append(("frame_only", name, r["n"], "ok" if good else "WRONG"))
    return ok, f"{out}", _img(frame)


def case_scram_trace():
    """band_of bridges the trace laid over the middle of the band (one band,
    not two halves); judge_collapse takes a frame round nothing folded to a
    third as hollow and fails the ring left full height; no band at all
    (the picture all under the trace) passes with nothing outside; and the
    glow's centre is where the dot is over a background half grey, half the
    window behind (warm_centre by the glow's strength, not red's rise);
    judge_dot before the end passes a trace still wide, after it fails it."""
    sc = _scram_scene()
    B0, W0 = _img(sc["b0"]), _img(sc["w0"])
    reg = pix.drawn_box(B0, W0)
    reg = (reg[0] - 8, reg[1] - 8, reg[2] + 8, reg[3] + 8)
    ww = sc["wb"][2] - sc["wb"][0]
    cx, cy = sc["centre"]
    out, ok = [], True
    # a band 40 px tall parted by a 6 px trace
    a = sc["b0"].copy()
    inx = (sc["X"] > sc["wb"][0]) & (sc["X"] < sc["wb"][2])
    a[inx & (np.abs(sc["Y"] - cy) <= 20)] = (163, 135, 93)
    a = _glow(a, np.where(inx & (np.abs(sc["Y"] - cy) <= 3), 1.0, 0.0))
    fr = pix.scram_frame(_img(a), B0, reg)
    good, d = pix.judge_collapse(fr, ww, (cy, cy), (34, 46))
    ok = ok and good
    out.append(("band parted by the trace", "ok" if good else "WRONG", d))
    # a frame folded to a third about the centre, and the ring left
    Y3 = cy + (sc["Y"] - cy) * 3
    ring3 = np.zeros_like(sc["ring"])
    yi = np.clip(np.rint(Y3 - 0.5).astype(int), 0, sc["ring"].shape[0] - 1)
    ring3 = sc["ring"][yi, np.arange(sc["ring"].shape[1])[None, :].repeat(sc["ring"].shape[0], 0)] & (np.abs(Y3 - cy) < 200)
    f3 = sc["b0"].copy()
    f3[ring3] = GREEN
    fr = pix.scram_frame(_img(f3), B0, reg)
    h3 = (sc["wb"][3] - sc["wb"][1]) / 3
    good, d = pix.judge_collapse(fr, ww, (cy, cy), (h3 - 6, h3 + 6), hollow=True)
    ok = ok and good
    out.append(("a frame folded to a third, hollow", "ok" if good else "WRONG", d))
    fr = pix.scram_frame(_img(_sc_fault(sc, sc["b0"], "ring-left")), B0, reg)
    bad, d = pix.judge_collapse(fr, ww, (cy, cy), (h3 - 6, h3 + 6), hollow=True)
    ok = ok and not bad
    out.append(("the ring left full height, hollow", "caught" if not bad else "MISSED", d["why"]))
    # no band: the trace alone
    a = _glow(sc["b0"].copy(), np.where(inx, np.exp(-np.abs(sc["Y"] - cy) / 3), 0.0))
    fr = pix.scram_frame(_img(a), B0, reg)
    good, d = pix.judge_collapse(fr, ww, (cy, cy), (0, 12))
    ok = ok and good
    out.append(("the trace alone", "ok" if good else "WRONG", d))
    # the dot on the edge of the window behind (x 450)
    at = (450.0, cy)
    sc2 = dict(sc, centre=at)
    c = pix.warm_centre(pix.scram_frame(_img(_sc_dot(sc2)), B0, reg))
    good = c is not None and abs(c[0] - at[0]) <= 1.0 and abs(c[1] - at[1]) <= 1.0
    ok = ok and good
    out.append(("warm_centre half over the window behind", c, "ok" if good else "WRONG"))
    # a trace 200 px wide, 2 tall, with its glow
    r = np.hypot(np.maximum(np.abs(sc["X"] - cx) - 100, 0), sc["Y"] - cy)
    a = _glow(sc["b0"].copy(), np.clip(np.exp(-r / 8), 0, 1))
    a[(np.abs(sc["X"] - cx) < 100) & (np.abs(sc["Y"] - cy) < 1)] = (196, 152, 89)
    fr = pix.scram_frame(_img(a), B0, reg)
    g1, d1 = pix.judge_dot(fr, sc["centre"], late=False)
    g2, d2 = pix.judge_dot(fr, sc["centre"], late=True)
    good = g1 and not g2
    ok = ok and good
    out.append(("judge_dot: a trace 200 px wide, before / after the end", d1["why"], d2["why"], "ok" if good else "WRONG"))
    return ok, f"{out}", _img(f3)


def case_scram_plate():
    """plate_of: the caption plate centred on the window in a calm burst
    passes; one off centre, a bar wider than the window, and a plate over
    opaque corners fail."""
    sc = _scram_scene()
    W0 = _img(sc["w0"])
    reg = (150, 150, 700, 560)
    cx, cy = sc["centre"]

    def with_plate(a, x0, y0, x1, y1):
        a = a.copy()
        a[y0:y1, x0:x1] = a[y0:y1, x0:x1] * 0.1 + 0.9 * np.array((204, 59, 61), float)
        a[y0 + 10:y1 - 10, x0 + 20:x1 - 20:7] = (250, 250, 247)  # the word
        return a

    w, h = 160, 50
    right = with_plate(sc["w0"], int(cx - w / 2), int(cy - h / 2), int(cx + w / 2), int(cy + h / 2))
    p = pix.plate_of(_img(right), W0, reg, sc["wb"])
    out, ok = [("right", pix.plate_ok(p), p)], pix.plate_ok(p)
    for name, a in (("off centre", with_plate(sc["w0"], int(cx - w / 2) + 40, int(cy - h / 2), int(cx + w / 2) + 40, int(cy + h / 2))),
                    ("a bar wider than the window", with_plate(sc["w0"], 160, int(cy - h / 2), 650, int(cy + h / 2))),
                    ("over opaque corners", _sc_fault(sc, right, "opaque-corners"))):
        q = pix.plate_of(_img(a), W0, reg, sc["wb"])
        caught = not pix.plate_ok(q)
        ok = ok and caught
        out.append((name, "caught" if caught else "MISSED", q))
    return ok, f"{out}", _img(right)


CASES = (("outline", case_outline), ("borders-exact", case_borders), ("shadow-of-shape", case_shadow), ("shadow-colour", case_shadow_colour), ("shadow-vs-hyprland", case_shadow_vs_hyprland),
         ("round-corners", case_round_corners), ("sdf", case_sdf), ("scram-warm", case_scram_warm), ("scram-burst", case_scram_burst),
         ("scram-collapse", case_scram_collapse), ("scram-phases", case_scram_phases), ("scram-backdrop", case_scram_backdrop), ("scram-plate", case_scram_plate),
         ("scram-mix", case_scram_mix), ("scram-trace", case_scram_trace))


def run(save_dir=None):
    """[(name, ok, detail)], the pictures saved into save_dir when given."""
    res = []
    for name, fn in CASES:
        try:
            ok, detail, img = fn()
        except Exception as e:  # a check that throws has failed
            ok, detail, img = False, f"exception {e!r}", None
        if save_dir is not None and img is not None:
            img.save(Path(save_dir) / f"selftest-{name}.png")
        res.append((name, bool(ok), detail))
    return res


if __name__ == "__main__":
    d = sys.argv[1] if len(sys.argv) > 1 else None
    if d:
        Path(d).mkdir(parents=True, exist_ok=True)
    results = run(d)
    for name, ok, detail in results:
        print(f"{'PASS' if ok else 'FAIL'} {name}: {detail}")
    sys.exit(0 if all(ok for _, ok, _ in results) else 1)
