# hyprland-plugin/tests/vm/pix.py
# Pixel checks for the plugins' VM suite (helpers.py imports it; so does
# pix_selftest.py, on synthetic pictures, with no VM). Coordinates: device
# px of the screenshot (monitor at 0,0), outlines in global logical px
# unless a function says device px. Needs Pillow and numpy.
import math

import numpy as np


def _rnd(v):
    # std::round: halves away from zero (Python's round() goes to even:
    # round(4.5) is 4, Hyprland's border at 3 px and scale 1.5 is 5)
    return math.floor(v + 0.5) if v >= 0 else -math.floor(-v + 0.5)


def classify(p):
    r, g, b = p[:3]
    if g >= 170 and r <= 100 and b <= 100:
        return "A"  # active border green
    if r >= 170 and g <= 100 and b <= 100:
        return "I"  # inactive border red
    if (b >= 170 and r <= 80 and g <= 80) or (28 <= r <= 44 and abs(r - g) <= 3 and abs(r - b) <= 3):
        return "W"  # foot's own background (its default 242424)
    if abs(r - 128) <= 12 and abs(g - 128) <= 12 and abs(b - 128) <= 12:
        return "G"  # background grey
    if r >= 150 and 90 <= g <= 160 and b <= 60:
        return "Q"  # the darkroom stand-in's amber
    if r >= 130 and b >= 130 and g <= 80 and abs(r - b) <= 12:
        return "M"  # debug magenta (antialiased)
    return "?"


def point_in(contours, x, y):
    inside = False
    for c in contours:
        n = len(c)
        for i in range(n):
            x1, y1 = c[i]
            x2, y2 = c[(i + 1) % n]
            if (y1 > y) != (y2 > y):
                xi = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
                if xi > x:
                    inside = not inside
    return inside


def seg_dist(px, py, x1, y1, x2, y2):
    dx, dy = x2 - x1, y2 - y1
    L2 = dx * dx + dy * dy
    t = 0.0 if L2 == 0 else max(0.0, min(1.0, ((px - x1) * dx + (py - y1) * dy) / L2))
    qx, qy = x1 + t * dx, y1 + t * dy
    return math.hypot(px - qx, py - qy)


def outline_dist(contours, x, y):
    best = 1e18
    for c in contours:
        n = len(c)
        for i in range(n):
            x1, y1 = c[i]
            x2, y2 = c[(i + 1) % n]
            best = min(best, seg_dist(x, y, x1, y1, x2, y2))
    return best


def to_dev(box, scale, x, y):
    # where Hyprland puts a window: its box position rounded to device px
    bx, by = box[0], box[1]
    ax, ay = round(bx * scale), round(by * scale)
    return ax + (x - bx) * scale, ay + (y - by) * scale


def px(img, x, y):
    W, H = img.size
    xi, yi = int(math.floor(x)), int(math.floor(y))
    if xi < 0 or yi < 0 or xi >= W or yi >= H:
        return (0, 0, 0)
    return img.getpixel((xi, yi))


def band(img, P, n, want, lo=-6, hi=14):
    """Walk along the outward normal n from the edge point P (device px).
    Returns (first, last, profile): the band of `want` pixels nearest the
    edge as offsets [first, last) in px, or None."""
    prof = []
    for k in range(lo, hi):
        q = (P[0] + n[0] * (k + 0.5), P[1] + n[1] * (k + 0.5))
        prof.append((k, classify(px(img, *q))))
    # the run of `want` that starts nearest 0
    runs, cur = [], None
    for k, c in prof:
        if c in want:
            if cur is None:
                cur = [k, k + 1]
            else:
                cur[1] = k + 1
        else:
            if cur is not None:
                runs.append(cur)
                cur = None
    if cur is not None:
        runs.append(cur)
    if not runs:
        return None, None, "".join(c for _, c in prof)
    best = min(runs, key=lambda r: abs(r[0]))
    return best[0], best[1], "".join(c for _, c in prof)


def hypr_box(box, scale):
    """CBox{x, y, w, h}.scale(scale).round() (hyprutils): the device px
    Hyprland draws a window and its border round, as (x0, y0, x1, y1)."""
    x, y, w, h = box
    xs, ys = x * scale, y * scale
    X0, Y0 = _rnd(xs), _rnd(ys)
    return X0, Y0, X0 + _rnd(xs + w * scale - X0), Y0 + _rnd(ys + h * scale - Y0)


def check_outline(img, contours, box, scale, bw, want, min_len_dev=10.0, ts=(0.3, 0.5, 0.7), tol=1.0, tol_diag=1.6, dev=None):
    """The border band along every edge of the outline: it starts on the
    outline (first ~ 0) and is round(bw*scale) px wide. `dev`: where a
    global logical point lands in device px (default: the box's rounded
    origin plus the plain scale; snapper() for a fractional box)."""
    thick = _rnd(bw * scale)
    if dev is None:
        dev = lambda x, y: to_dev(box, scale, x, y)
    samples = []
    for ci, c in enumerate(contours):
        n = len(c)
        for i in range(n):
            x1, y1 = c[i]
            x2, y2 = c[(i + 1) % n]
            L = math.hypot(x2 - x1, y2 - y1)
            if L * scale < min_len_dev:
                continue
            nx, ny = (y2 - y1) / L, -(x2 - x1) / L
            mx, my = (x1 + x2) / 2, (y1 + y2) / 2
            if point_in(contours, mx + nx * 0.4, my + ny * 0.4):
                nx, ny = -nx, -ny
            axis = abs(nx) < 1e-6 or abs(ny) < 1e-6
            for t in ts:
                qx, qy = x1 + (x2 - x1) * t, y1 + (y2 - y1) * t
                # skip samples where another edge of the outline is close
                # (concave corners, thin parts): the band there is the other edge's too
                near_other = False
                for cj, d in enumerate(contours):
                    m = len(d)
                    for j in range(m):
                        if cj == ci and j == i:
                            continue
                        if seg_dist(qx + nx * bw, qy + ny * bw, *d[j], *d[(j + 1) % m]) < bw + 3:
                            near_other = True
                if near_other:
                    continue
                P = dev(qx, qy)
                first, last, prof = band(img, P, (nx, ny), want)
                lim = tol if axis else tol_diag
                ok = first is not None and abs(first) <= lim and abs(last - thick) <= lim
                samples.append({"c": ci, "e": i, "t": t, "dev": [round(P[0], 1), round(P[1], 1)], "n": [round(nx, 3), round(ny, 3)], "first": first, "last": last, "ok": ok, "prof": prof})
    bad = [s for s in samples if not s["ok"]]
    axisv = [(s["first"], s["last"]) for s in samples if (abs(s["n"][0]) < 1e-3 or abs(s["n"][1]) < 1e-3) and s["first"] is not None]
    return {"thick": thick, "axis": axisv, "n": len(samples), "bad": len(bad), "bad_samples": bad[:64], "firsts": sorted({s["first"] for s in samples if s["first"] is not None}), "lasts": sorted({s["last"] for s in samples if s["last"] is not None})}


def check_joins(img, contours, box, scale, bw, want, tol=1.5, dev=None, min_turn_deg=0.0):
    """Corners and joins: at every vertex of the outline, walk out along the
    bisector of its two edges (and a little way in) and compare each pixel
    with what a border `thick` px wide outside the outline gives there
    (outside the shape and within `thick` device px of any edge: round
    outside corners, the two bands meeting in an inside corner). Pixels
    within `tol` of the band's edges are not judged (antialiasing, a
    snapped edge). A gap in the band at a corner, a band that stops short,
    a second line beyond it, or border colour inside the shape all fail."""
    thick = _rnd(bw * scale)
    if dev is None:
        dev = lambda x, y: to_dev(box, scale, x, y)
    dc = [[dev(x, y) for (x, y) in c] for c in contours]
    samples, bad, kinds = 0, [], {"convex": 0, "concave": 0, "smooth": 0}
    verts = 0
    for ci, c in enumerate(dc):
        n = len(c)
        for i in range(n):
            px0, py0 = c[(i - 1) % n]
            cx, cy = c[i]
            qx, qy = c[(i + 1) % n]
            l1, l2 = math.hypot(cx - px0, cy - py0), math.hypot(qx - cx, qy - cy)
            if l1 < 1e-6 or l2 < 1e-6:
                continue
            d1 = ((cx - px0) / l1, (cy - py0) / l1)
            d2 = ((qx - cx) / l2, (qy - cy) / l2)
            # outward normals of the two edges (the side that is not the shape)
            ns = []
            for (d, (mx, my)) in ((d1, ((px0 + cx) / 2, (py0 + cy) / 2)), (d2, ((cx + qx) / 2, (cy + qy) / 2))):
                nx, ny = d[1], -d[0]
                if point_in(dc, mx + nx * 0.4, my + ny * 0.4):
                    nx, ny = -nx, -ny
                ns.append((nx, ny))
            bxv, byv = ns[0][0] + ns[1][0], ns[0][1] + ns[1][1]
            bl = math.hypot(bxv, byv)
            if bl < 1e-3:
                continue
            bxv, byv = bxv / bl, byv / bl
            cr = d1[0] * d2[1] - d1[1] * d2[0]
            turn = math.degrees(math.atan2(abs(cr), d1[0] * d2[0] + d1[1] * d2[1]))
            if turn < min_turn_deg:
                continue
            # the bisector of the two outward normals points out of the
            # shape at a convex corner and into the notch at a concave one:
            # the band's side both times. The chord between the neighbours
            # tells which it is (inside the shape: convex).
            ml = math.hypot((px0 + qx) / 2 - cx, (py0 + qy) / 2 - cy) or 1.0
            chord_in = point_in(dc, cx + ((px0 + qx) / 2 - cx) / ml * 0.6, cy + ((py0 + qy) / 2 - cy) / ml * 0.6)
            kind = "smooth" if turn < 12 else ("convex" if chord_in else "concave")
            kinds[kind] += 1
            verts += 1
            prof = []
            wrong = []
            for k in range(-5, 2 * thick + 8):
                X, Y = cx + bxv * (k + 0.5), cy + byv * (k + 0.5)
                d = outline_dist(dc, X, Y)
                inside = point_in(dc, X, Y)
                expect = (not inside) and d <= thick
                unsure = d < tol or abs(d - thick) < tol
                got = classify(px(img, X, Y))
                prof.append(got if not unsure else got.lower())
                if unsure:
                    continue
                samples += 1
                if expect != (got in want):
                    wrong.append((k, "band" if expect else "none", got))
            if wrong:
                bad.append({"c": ci, "v": i, "kind": kind, "dev": [round(cx, 1), round(cy, 1)], "turn": round(turn, 1), "wrong": wrong[:4], "prof": "".join(prof)})
    return {"thick": thick, "vertices": verts, "kinds": kinds, "n": samples, "bad": len(bad), "bad_samples": bad[:24]}


def rgb_array(img):
    return np.asarray(img.convert("RGB")).astype(np.int32)


def sdf(contours, x0, y0, w, h):
    """Signed distance from every px centre of the w x h block at x0, y0 to
    the outline (in the px the contours are given in): negative inside
    (even-odd over every contour), as the plugin's own program has it."""
    ys, xs = np.mgrid[0:h, 0:w]
    px_ = xs + x0 + 0.5
    py_ = ys + y0 + 0.5
    best = np.full((h, w), np.inf)
    inside = np.zeros((h, w), bool)
    for c in contours:
        n = len(c)
        for i in range(n):
            x1, y1 = c[i]
            x2, y2 = c[(i + 1) % n]
            dx, dy = x2 - x1, y2 - y1
            L2 = dx * dx + dy * dy
            if L2 == 0:
                d2 = (px_ - x1) ** 2 + (py_ - y1) ** 2
            else:
                t = np.clip(((px_ - x1) * dx + (py_ - y1) * dy) / L2, 0.0, 1.0)
                d2 = (px_ - x1 - t * dx) ** 2 + (py_ - y1 - t * dy) ** 2
            best = np.minimum(best, d2)
            if y1 != y2:
                cross = ((y1 > py_) != (y2 > py_)) & (px_ < x1 + (py_ - y1) * (x2 - x1) / (y2 - y1))
                inside ^= cross
    d = np.sqrt(best)
    return np.where(inside, -d, d)


def check_no_rect_border(img, contours, box, scale, bw, border=("A", "I")):
    """No rectangle border round the box where the outline is not: points
    just outside the box (corners, edge thirds) that are far from the outline
    must not be border coloured. And no second line anywhere: a point just
    beyond the band (bw + 2.5 px out from the middle of every edge, outside
    the shape, clear of every other edge's band) is not border coloured
    either; for a shape whose outline runs along the whole box (a hole in a
    rect) these are the samples that count: the far side of the box's band
    and the inside of the hole. Also no rounding: the box corners just inside
    are the app's own pixels where the shape leaves them out."""
    x, y, w, h = box
    out = []
    pts = []
    for fx in (0.0, 1.0 / 3, 0.5, 2.0 / 3, 1.0):
        pts.append((x + w * fx, y - bw / 2))
        pts.append((x + w * fx, y + h + bw / 2))
    for fy in (0.0, 1.0 / 3, 0.5, 2.0 / 3, 1.0):
        pts.append((x - bw / 2, y + h * fy))
        pts.append((x + w + bw / 2, y + h * fy))
    checked = 0
    for (qx, qy) in pts:
        if outline_dist(contours, qx, qy) < bw + 3:
            continue
        checked += 1
        c = classify(px(img, *to_dev(box, scale, qx, qy)))
        if c in border:
            out.append({"at": [round(qx, 1), round(qy, 1)], "class": c})
    beyond = 0
    for c in contours:
        n = len(c)
        for i in range(n):
            x1, y1 = c[i]
            x2, y2 = c[(i + 1) % n]
            L = math.hypot(x2 - x1, y2 - y1)
            if L * scale < 10:
                continue
            nx, ny = (y2 - y1) / L, -(x2 - x1) / L
            mx, my = (x1 + x2) / 2, (y1 + y2) / 2
            if point_in(contours, mx + nx * 0.4, my + ny * 0.4):
                nx, ny = -nx, -ny
            sx, sy = mx + nx * (bw + 2.5), my + ny * (bw + 2.5)
            if point_in(contours, sx, sy) or outline_dist(contours, sx, sy) < bw + 2:
                continue
            beyond += 1
            cl = classify(px(img, *to_dev(box, scale, sx, sy)))
            if cl in border:
                out.append({"at": [round(sx, 1), round(sy, 1)], "class": cl, "beyond": True})
    return {"checked": checked + beyond, "box_points": checked, "beyond_band": beyond, "bad": len(out), "bad_points": out}


def count_classes(img, region=None):
    W, H = img.size
    x0, y0, x1, y1 = region or (0, 0, W, H)
    x0, y0 = max(0, int(x0)), max(0, int(y0))
    x1, y1 = min(W, int(x1)), min(H, int(y1))
    counts = {}
    crop = img.crop((x0, y0, x1, y1))
    for p in crop.getdata():
        c = classify(p)
        counts[c] = counts.get(c, 0) + 1
    return counts


# ---------------------------------------------------------------- SCRAM (section scram)
# A SCRAM close is judged against two pictures of the same screen: B0, the
# screen without the closing window, and W0, with it (its border and shadow
# too). Seamless means every shot of the close is W0 while the picture is
# whole, then B0 but for the folding picture and the warm glow, then B0.
# Regions are device px (x0, y0, x1, y1).


def _clip_region(img, region):
    W, H = img.size
    x0, y0, x1, y1 = region
    return max(0, int(x0)), max(0, int(y0)), min(W, int(x1)), min(H, int(y1))


def warm_mask(s, b, tol=3, glow=(255, 255, 114)):
    """Which px of s (an int RGB array) are b, what is behind, mixed toward
    the glow colour: the trace, the dot and the afterglow composited over
    the screen (amber min(col.glow * 1.6, 1) is (255, 255, 114)). From the
    red channel's rise the mix g; the green and blue it implies must be the
    glow's (green within 40, blue within 50: rounding at small g). Under
    g = 0.1 a px only has to warm the right way: red and green up alike,
    blue not up past the glow's. Not warm: anything darker, a border's
    green, magenta, grey, the picture burning amber (its green falls
    short)."""
    s = s.astype(np.float64)
    b = b.astype(np.float64)
    G = np.array(glow, np.float64)
    d = s - b
    g = d[..., 0] / np.maximum(G[0] - b[..., 0], 1.0)
    with np.errstate(divide="ignore", invalid="ignore"):
        tg = b[..., 1] + d[..., 1] / g
        tb = b[..., 2] + d[..., 2] / g
    strong = (g >= 0.1) & (g <= 1.02) & (np.abs(tg - G[1]) <= 40) & (np.abs(tb - G[2]) <= 50)
    want_g = g * (G[1] - b[..., 1])
    want_b = g * (G[2] - b[..., 2])
    faint = (d[..., 0] > 0) & (g < 0.1) & (np.abs(d[..., 1] - want_g) <= tol + 1) & (np.abs(d[..., 2] - want_b) <= tol + 1)
    return strong | faint


def same_as(img, ref, region, tol=3, mask=None):
    """px of region (or of `mask` over it, a bool array the region's size)
    that differ from ref by more than tol in a channel: the count, how many
    were looked at, the bounding box of the ones that differ, and a few."""
    x0, y0, x1, y1 = _clip_region(img, region)
    a = rgb_array(img.crop((x0, y0, x1, y1)))
    r = rgb_array(ref.crop((x0, y0, x1, y1)))
    off = np.abs(a - r).max(axis=2) > tol
    if mask is not None:
        off &= mask
    ys, xs = np.nonzero(off)
    box = (int(xs.min()) + x0, int(ys.min()) + y0, int(xs.max()) + x0 + 1, int(ys.max()) + y0 + 1) if len(xs) else None
    ex = [((int(x) + x0, int(y) + y0), tuple(int(v) for v in a[y, x]), tuple(int(v) for v in r[y, x])) for y, x in list(zip(ys, xs))[:: max(1, len(xs) // 5)][:5]]
    return {"n": int(off.sum()), "of": int(off.size if mask is None else mask.sum()), "box": box, "examples": ex}


def darker_px(img, B0, W0, region, by=8, mask=None):
    """px of region (or of `mask` over it) darker than both B0 and W0 in
    every channel by more than `by`: something dark drawn where there was
    only the window or what is behind (opaque corners, a box behind), and
    not the window's own shadow or edge at another strength (lighter, or
    one channel off); the count, how many were looked at, a few."""
    x0, y0, x1, y1 = _clip_region(img, region)
    a = rgb_array(img.crop((x0, y0, x1, y1)))
    b = rgb_array(B0.crop((x0, y0, x1, y1)))
    w = rgb_array(W0.crop((x0, y0, x1, y1)))
    off = ((a < b - by) & (a < w - by)).all(axis=2)
    if mask is not None:
        off &= mask
    ys, xs = np.nonzero(off)
    ex = [((int(x) + x0, int(y) + y0), tuple(int(c) for c in a[y, x]), tuple(int(c) for c in w[y, x])) for y, x in list(zip(ys, xs))[:: max(1, len(xs) // 3)][:3]]
    return {"n": int(off.sum()), "of": int(off.size if mask is None else mask.sum()), "examples": ex}


def frame_only(B0, W0, region, content, tol=3, edge=2):
    """W0 with its content taken out: what a window whose surface was gone
    (but not its border and shadow) looks like over B0. content: the
    content's colour; px of it inside region become B0's, and the px within
    `edge` of them are left out of a comparison (their mix unknown).
    Returns the picture, a mask of the px to compare and the content's
    mask, both the region's size."""
    from PIL import Image

    x0, y0, x1, y1 = _clip_region(W0, region)
    w = rgb_array(W0).copy()
    b = rgb_array(B0)
    sub = w[y0:y1, x0:x1]
    m = (np.abs(sub - np.array(content, int)).max(axis=2) <= tol)
    sub[m] = b[y0:y1, x0:x1][m]
    w[y0:y1, x0:x1] = sub
    grow = m.copy()
    for dy in range(-edge, edge + 1):
        for dx in range(-edge, edge + 1):
            grow |= np.roll(np.roll(m, dy, axis=0), dx, axis=1)
    keep = ~(grow & ~m)
    return Image.fromarray(np.clip(w, 0, 255).astype(np.uint8)), keep, m


def drawn_box(B0, W0, tol=3):
    """The window as drawn (surface, border, shadow): the bounding box of
    the px where W0 differs from B0."""
    r = same_as(W0, B0, (0, 0, W0.size[0], W0.size[1]), tol)
    return r["box"]


def scram_frame(img, B0, region, tol=3):
    """One shot of a close, against B0 over region (the window as drawn,
    with a margin): the px that differ from B0 (`diff`), of them the warm
    glow (`warm`) and the rest (`pic`: the picture, or anything else drawn),
    as bool arrays the region's size, the rows and columns the picture
    spans, and how many px differ from B0 outside the region."""
    x0, y0, x1, y1 = _clip_region(img, region)
    A = rgb_array(img)
    R = rgb_array(B0)
    full = np.abs(A - R).max(axis=2) > tol
    a, r = A[y0:y1, x0:x1], R[y0:y1, x0:x1]
    diff = full[y0:y1, x0:x1]
    warm = diff & warm_mask(a, r, tol)
    pic = diff & ~warm
    out = int(full.sum() - diff.sum())
    ys, xs = np.nonzero(pic)
    return {"region": (x0, y0, x1, y1), "a": a, "r": r, "diff": diff, "warm": warm, "pic": pic, "outside": out,
            "rows": (int(ys.min()) + y0, int(ys.max()) + y0 + 1) if len(ys) else None,
            "cols": (int(xs.min()) + x0, int(xs.max()) + x0 + 1) if len(xs) else None,
            "n_diff": int(diff.sum()), "n_warm": int(warm.sum()), "n_pic": int(pic.sum())}


def scram_phase(fr, drawn_h, win_w):
    """What a shot shows, by its geometry alone: 'gone' (B0), 'afterglow'
    (warm glow only), 'burst' (a picture nearly as tall as the window as
    drawn), 'collapse' (a band, still half the window's width or more) or
    'dot'. drawn_h: the height of the window as drawn, win_w: the width of
    the window and its border, device px."""
    if fr["n_diff"] == 0:
        return "gone"
    if fr["n_pic"] == 0:
        return "afterglow"
    h = fr["rows"][1] - fr["rows"][0]
    w = fr["cols"][1] - fr["cols"][0]
    if h >= 0.9 * drawn_h:
        return "burst"
    if w >= 0.5 * win_w:
        return "collapse"
    return "dot"


PHASE_RANK = {"burst": 0, "collapse": 1, "dot": 2, "afterglow": 2, "gone": 3}


def band_of(fr, min_px, bridge=12, hollow=False):
    """The picture's band in a shot of the collapse: the rows (device px)
    where the picture has at least min_px px (a band is as wide as the
    window, the sides of a border ring left are not), as runs; runs
    `bridge` rows apart or less are one (the trace laid over the middle of
    the band is glow, not picture, and parts it); the longest run, its
    centre and height. hollow: the picture is a frame round nothing (a
    window whose content was gone when it closed): the band is then from
    the picture's first row to its last (its sides are no band's)."""
    x0, y0, x1, y1 = fr["region"]
    per_row = fr["pic"].sum(axis=1)
    rows = np.nonzero(per_row >= max(2, min_px))[0]
    runs = []
    for y in rows:
        if runs and y <= runs[-1][1] + bridge:
            runs[-1][1] = y + 1
        else:
            runs.append([y, y + 1])
    runs = [(int(a) + y0, int(b) + y0) for a, b in runs]
    if hollow and fr["rows"]:
        main = tuple(fr["rows"])
    else:
        main = max(runs, key=lambda r: r[1] - r[0]) if runs else None
    return {"runs": runs, "main": main, "centre": (main[0] + main[1]) / 2 if main else None, "h": main[1] - main[0] if main else 0}


def _kinds(a, r, m):
    """what the px of mask m look like, where nothing but glow may be: dark
    (all three channels down alike: a backdrop, a dark box), green (a border
    ring), magenta (col.backdrop set to magenta), other; counts"""
    d = a - r
    dark = m & (d < -8).all(axis=2) & (d.max(axis=2) - d.min(axis=2) <= 14)
    green = m & ~dark & (a[..., 1] >= a[..., 0] + 60) & (a[..., 1] >= a[..., 2] + 60)
    mag = m & ~dark & ~green & (d[..., 0] > 15) & (d[..., 2] > 15) & (d[..., 1] < np.minimum(d[..., 0], d[..., 2]) - 30)
    k = {"dark": int(dark.sum()), "green": int(green.sum()), "magenta": int(mag.sum())}
    k["other"] = int(m.sum()) - sum(k.values())
    return {n: v for n, v in k.items() if v}


def outside_band(fr, band, slack=3):
    """px drawn outside the band's rows (+-slack) that are not warm glow:
    the count, by kind (dark, green, magenta, other) and a few."""
    x0, y0, x1, y1 = fr["region"]
    m = fr["pic"].copy()
    if band["main"]:
        a, b = band["main"]
        m[max(0, a - slack - y0):max(0, b + slack - y0), :] = False
    ys, xs = np.nonzero(m)
    kinds = _kinds(fr["a"], fr["r"], m)
    ex = [((int(x) + x0, int(y) + y0), tuple(int(v) for v in fr["a"][y, x])) for y, x in list(zip(ys, xs))[:: max(1, len(xs) // 4)][:4]]
    return {"n": int(m.sum()), "kinds": kinds, "examples": ex}


def backdrop_px(img, ref, region, tol=3, ref2=None):
    """px of region pushed toward a backdrop compared with ref (and, when
    given, with ref2 too: B0 and W0, so that the window's own picture over
    what is behind does not count): `magenta` (red and blue up, green down,
    and the px magenta-hued: col.backdrop set to magenta) and `dark` (all
    three channels down alike: a dark box), with a few."""
    x0, y0, x1, y1 = _clip_region(img, region)
    a = rgb_array(img.crop((x0, y0, x1, y1)))

    # magenta itself, as a backdrop of it over anything is: red and blue
    # alike, green well under both (the window's blue shadow burning in the
    # fold goes violet, red far under blue, or pink with green high; a green
    # border moved is green)
    hue = (np.abs(a[..., 0] - a[..., 2]) <= 48) & (a[..., 1] < np.minimum(a[..., 0], a[..., 2]) - 30) & (a[..., 1] <= 0.5 * np.minimum(a[..., 0], a[..., 2]))

    def shifted(r):
        d = a - rgb_array(r.crop((x0, y0, x1, y1)))
        mag = hue & (d[..., 0] > 15) & (d[..., 2] > 15) & (d[..., 1] < np.minimum(d[..., 0], d[..., 2]) - 30)
        dark = (d < -8).all(axis=2) & (d.max(axis=2) - d.min(axis=2) <= 14)
        return mag, dark

    mag, dark = shifted(ref)
    if ref2 is not None:
        m2, d2 = shifted(ref2)
        mag, dark = mag & m2, dark & d2
    ys, xs = np.nonzero(mag)
    return {"magenta": int(mag.sum()), "dark": int(dark.sum()),
            "examples": [((int(x) + x0, int(y) + y0), tuple(int(v) for v in a[y, x])) for y, x in list(zip(ys, xs))[:4]]}


def warm_centre(fr, min_g=0.15, red=255):
    """The centre of the glow, weighted by its strength g (the red
    channel's rise over B0 against the room red has left: what the glow
    composited over B0 gives whatever is behind; a fixed rise would favour
    a dark background, which has more room), over the px with g >= min_g:
    the dot and what is left of the trace, device px; None when there is
    none."""
    x0, y0 = fr["region"][:2]
    a, r = fr["a"].astype(np.float64), fr["r"].astype(np.float64)
    g = (a[..., 0] - r[..., 0]) / np.maximum(red - r[..., 0], 1.0)
    w = np.where(fr["diff"] & (g >= min_g), np.minimum(g, 1.0), 0.0)
    if w.sum() <= 0:
        return None
    ys, xs = np.nonzero(w)
    ws = w[ys, xs]
    return (float((xs * ws).sum() / ws.sum()) + x0 + 0.5, float((ys * ws).sum() / ws.sum()) + y0 + 0.5, int(len(xs)))


def plate_of(img, W0, region, win, tol=3):
    """The caption plate in a shot of the burst (a calm picture, so the
    shot is W0 but for the plate): the box of the px that differ from W0,
    how much of it differs (a plate fills its box), its centre against the
    centre of win (the window and its border), and whether it lies inside
    win."""
    r = same_as(img, W0, region, tol)
    if not r["box"]:
        return {"n": 0, "box": None}
    bx0, by0, bx1, by1 = r["box"]
    cx, cy = (bx0 + bx1) / 2, (by0 + by1) / 2
    wx, wy = (win[0] + win[2]) / 2, (win[1] + win[3]) / 2
    fill = r["n"] / max(1, (bx1 - bx0) * (by1 - by0))
    inside = bx0 >= win[0] and by0 >= win[1] and bx1 <= win[2] and by1 <= win[3]
    return {"n": r["n"], "box": r["box"], "fill": round(fill, 3), "off": (round(cx - wx, 1), round(cy - wy, 1)), "inside": inside}


def plate_ok(p, max_off=3.0, min_fill=0.85):
    return p["box"] is not None and p["inside"] and abs(p["off"][0]) <= max_off and abs(p["off"][1]) <= max_off and p["fill"] >= min_fill


def judge_collapse(fr, win_w, centre_range, h_range, slack=3, stray=0.001, hollow=False):
    """A shot of the collapse: one band of picture, its centre within
    centre_range (+-3 px; the fold is about the window's centre, so a
    shadow offset moves the band's own centre by sy times half of it) and
    its height within h_range (the fold's sy over the time the shot may
    have been taken, times the picture's height), and nothing but warm glow
    outside its rows (+-slack): no dark box, no border ring, no corners.
    stray: the share of the region's px allowed astray (edges). No band
    (the picture all under the trace) is right if nothing is outside it.
    hollow: see band_of."""
    band = band_of(fr, 0.3 * win_w, hollow=hollow)
    ob = outside_band(fr, band, slack)
    x0, y0, x1, y1 = fr["region"]
    why = []
    if band["main"]:
        if not centre_range[0] - 3 <= band["centre"] <= centre_range[1] + 3:
            why.append(f"band centre {band['centre']:.1f}, {centre_range[0]:.1f}..{centre_range[1]:.1f} expected (the window's centre{' with the fold' if centre_range[0] != centre_range[1] else ''})")
        if not h_range[0] <= band["h"] <= h_range[1]:
            why.append(f"band {band['h']} px tall, {h_range[0]:.0f}..{h_range[1]:.0f} expected")
    if ob["n"] > stray * (x1 - x0) * (y1 - y0):
        why.append(f"{ob['n']} px outside the band that are not glow: {ob['kinds']} e.g. {ob['examples']}")
    return not why, {"band": band["main"], "h": band["h"], "outside": ob["n"], "kinds": ob["kinds"], "why": why}


def judge_dot(fr, centre, size=48, off=3.0, late=True):
    """A shot of the trace shrinking to the dot, the dot or its afterglow:
    the glow (with what is left of the trace in it) centred on the window's
    centre (+-off px); late (the collapse over by the clock): the picture
    left, if any, within a size x size box there, all of it (a
    border ring left, opaque corners: px far from the dot)."""
    why = []
    if fr["n_pic"] and late:
        (cx0, cx1), (cy0, cy1) = fr["cols"], fr["rows"]
        if cx1 - cx0 > size or cy1 - cy0 > size:
            why.append(f"picture left {cx1 - cx0}x{cy1 - cy0} px")
        mx, my = (cx0 + cx1) / 2, (cy0 + cy1) / 2
        if abs(mx - centre[0]) > off + 1 or abs(my - centre[1]) > off + 1:
            why.append(f"picture centred at ({mx:.1f}, {my:.1f}), the window at ({centre[0]:.1f}, {centre[1]:.1f})")
    elif fr["n_pic"]:
        # still a line: as wide as the trace may be, no taller than a dot
        (cx0, cx1), (cy0, cy1) = fr["cols"], fr["rows"]
        if cy1 - cy0 > size:
            why.append(f"picture left {cx1 - cx0}x{cy1 - cy0} px (taller than a trace)")
    wc = warm_centre(fr)
    if wc and (abs(wc[0] - centre[0]) > off or abs(wc[1] - centre[1]) > off):
        why.append(f"glow centred at ({wc[0]:.1f}, {wc[1]:.1f}), the window at ({centre[0]:.1f}, {centre[1]:.1f})")
    return not why, {"pic": fr["n_pic"], "warm": fr["n_warm"], "glow_at": wc and (round(wc[0], 1), round(wc[1], 1)), "why": why}
