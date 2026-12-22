# hyprland-plugin/tests/tools/refraster.py
# Reference rasteriser: exact-geometry, supersampled coverage in numpy.
#   glsl.sh reference SPEC.json OUT.png [--ss N]
# SPEC (logical px, y down, origin top-left; drawn in order, premultiplied over):
# {"size": [w, h], "scale": 1.6,
#  "shapes": [
#   {"type": "polygon", "points": [[x,y],...], "rule": "evenodd"|"nonzero",
#    "fill": [r,g,b,a], "stroke": [r,g,b,a], "width": 2, "align": "center"|"inside"|"outside"},
#   {"type": "rects", "rects": [[x,y,w,h],...], "fill": ..., "stroke": ..., "width": ..., "align": ...}]}
# Colours straight (not premultiplied) 0..1. A "rects" stroke runs round the
# outline of the union (not each rect). Target is round(size*scale) px; each
# pixel samples N x N points (default 8) at sample centres.
# Writes OUT.png (straight RGBA) and OUT.png.npy (float premultiplied RGBA).
import sys, json, argparse, numpy as np
from PIL import Image

def grid(W, H, scale, ss):
    o = (np.arange(ss) + 0.5) / ss
    xs = (np.arange(W)[:, None] + o[None, :]).reshape(-1) / scale
    ys = (np.arange(H)[:, None] + o[None, :]).reshape(-1) / scale
    return np.meshgrid(xs, ys)  # shape (H*ss, W*ss), logical coords

def poly_inside(X, Y, pts, rule):
    wind = np.zeros(X.shape, np.int32); n = len(pts)
    for i in range(n):
        (x0, y0), (x1, y1) = pts[i], pts[(i + 1) % n]
        up = (y0 <= Y) & (y1 > Y); dn = (y1 <= Y) & (y0 > Y)
        with np.errstate(divide='ignore', invalid='ignore'):
            cross = (x1 - x0) * (Y - y0) - (X - x0) * (y1 - y0)
        wind += np.where(up & (cross > 0), 1, 0) - np.where(dn & (cross < 0), 1, 0)
    return (wind % 2 == 1) if rule == 'evenodd' else (wind != 0)

def seg_dist(X, Y, segs):
    d = np.full(X.shape, np.inf)
    for (x0, y0), (x1, y1) in segs:
        dx, dy = x1 - x0, y1 - y0; L = dx * dx + dy * dy
        t = np.clip(((X - x0) * dx + (Y - y0) * dy) / L, 0, 1) if L > 0 else 0
        d = np.minimum(d, np.hypot(X - (x0 + t * dx), Y - (y0 + t * dy)))
    return d

def rects_outline(rects):
    # boundary of the union: every rect edge, cut where other rects cover it
    xs = sorted({v for x, y, w, h in rects for v in (x, x + w)}); ys = sorted({v for x, y, w, h in rects for v in (y, y + h)})
    def cov(px, py): return any(x <= px < x + w and y <= py < y + h for x, y, w, h in rects)
    segs = []
    for x in xs:  # vertical edges, per y cell
        for y0, y1 in zip(ys, ys[1:]):
            m = (y0 + y1) / 2; e = 1e-9
            if cov(x - e, m) != cov(x + e, m): segs.append(((x, y0), (x, y1)))
    for y in ys:
        for x0, x1 in zip(xs, xs[1:]):
            m = (x0 + x1) / 2; e = 1e-9
            if cov(m, y - e) != cov(m, y + e): segs.append(((x0, y), (x1, y)))
    return segs

def masks(sh, X, Y):
    if sh['type'] == 'polygon':
        pts = [tuple(p) for p in sh['points']]
        inside = poly_inside(X, Y, pts, sh.get('rule', 'nonzero'))
        segs = list(zip(pts, pts[1:] + pts[:1]))
    else:
        inside = np.zeros(X.shape, bool)
        for x, y, w, h in sh['rects']:
            inside |= (X >= x) & (X < x + w) & (Y >= y) & (Y < y + h)
        segs = rects_outline(sh['rects'])
    stroke = None
    if sh.get('stroke'):
        w = sh.get('width', 1.0); d = seg_dist(X, Y, segs); al = sh.get('align', 'center')
        stroke = (d <= w / 2) if al == 'center' else ((d <= w) & inside) if al == 'inside' else ((d <= w) & ~inside)
    return inside, stroke

def render(spec, ss=8):
    s = spec.get('scale', 1.0); W = max(1, round(spec['size'][0] * s)); H = max(1, round(spec['size'][1] * s))
    X, Y = grid(W, H, s, ss)
    out = np.zeros((H, W, 4))
    def over(mask, col):
        c = mask.reshape(H, ss, W, ss).mean(axis=(1, 3))[..., None] * col[3]
        src = np.dstack([c * np.array(col[:3]), c])
        out[:] = src + out * (1 - c)
    for sh in spec['shapes']:
        inside, stroke = masks(sh, X, Y)
        if sh.get('fill'): over(inside, sh['fill'])
        if stroke is not None: over(stroke, sh['stroke'])
    return out

if __name__ == '__main__':
    ap = argparse.ArgumentParser(); ap.add_argument('spec'); ap.add_argument('out'); ap.add_argument('--ss', type=int, default=8)
    a = ap.parse_args()
    px = render(json.load(open(a.spec)), a.ss)
    np.save(a.out + '.npy', px.astype('f4'))
    al = px[..., 3:4]; st = np.dstack([np.where(al > 0, px[..., :3] / np.maximum(al, 1e-9), 0), al])
    Image.fromarray((np.clip(st, 0, 1) * 255 + 0.5).astype('u1'), 'RGBA').save(a.out)
    print(f'{a.out}: {px.shape[1]}x{px.shape[0]}')
