# hyprland-plugin/tests/vm/pix_selftest.py
# The pixel checks of pix.py tried on synthetic pictures: each check passes
# a picture that is right and fails one with the fault it is there to find
# (a soft border row, a hollow shadow, a shadow under the window, a corner
# rounded the wrong way). No VM, no compositor:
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


CASES = (("outline", case_outline), ("borders-exact", case_borders), ("shadow-of-shape", case_shadow), ("shadow-colour", case_shadow_colour), ("shadow-vs-hyprland", case_shadow_vs_hyprland),
         ("round-corners", case_round_corners), ("sdf", case_sdf))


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
