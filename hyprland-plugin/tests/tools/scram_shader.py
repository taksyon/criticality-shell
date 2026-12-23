# hyprland-plugin/tests/tools/scram_shader.py
# The SCRAM shader offscreen: is the close seamless? (run by scram_shader.sh)
#   python3 -I scram_shader.py --vert V --frag F --main main.cpp --render render.py --out DIR
# Renders the shader at fixed t with render.py over a snapshot made here, as
# Hyprland's makeSnapshotFB gives one: premultiplied, cleared to (0,0,0,0)
# round the window, the window with rounded (see-through) corners, a 3 px
# border, a translucent strip and, in scene B, a shadow offset down and to
# the right (so the drawing box is bigger than the window, asymmetrically).
# Two sets of knobs: K0 (intensity, static, split and shear 0: the picture
# is the snapshot, only folded) and KD (every knob at main.cpp's default).
# col.backdrop is magenta throughout and backdrop_alpha is main.cpp's
# default, so any backdrop at all shows up as magenta.
#
# The checks (each failure is named, with the scene, knobs and t):
#   premultiplied   rgb <= a everywhere the snapshot has it so (Hyprland's
#                   CM shaders un-premultiply)
#   snapshot        K0 before the collapse: the output is the snapshot (the
#                   corners stay see-through, the strip and the shadow keep
#                   their alpha, nothing round the window)
#   corners         K0 before the collapse: alpha 0 where the snapshot is 0
#   env             K0, env 0.5: the snapshot times 0.5
#   only-glow       outside the folded picture (worked out from the fold
#                   below, a px of slack) a px is transparent or the glow's
#                   own colour, min(col.glow*1.6, 1) times its alpha
#   glow-edge       the glow is 0 on the target's outermost px
#   gone            t >= 1.7 (the dot has cooled): every px alpha 0
#   no-backdrop     no px tinted toward col.backdrop (magenta)
#   centred         scene B, K0, the dot: it sits on the window's centre,
#                   not the drawing box's
#   backdrop        a positive control for no-backdrop: scene B, K0 with
#                   backdrop_alpha 0.5 (the opt-in dead screen), before the
#                   collapse: the snapshot with col.backdrop * 0.5, ramped in
#                   by smoothstep(0, 0.25, t), under it over the whole box
#                   (magenta where the snapshot is clear), nothing more
#   snapshot-cm     scene D, K0 before the collapse: the output is the
#                   snapshot where it has rgb > a too (Hyprland's own shadow
#                   with colour management: shadow.glsl premultiplies in
#                   linear light and encodes back, so a 0.1 alpha carries
#                   0.35 blue); a shader clamping rgb to a pales the shadow
# Scene C is a big window, so the dot itself covers px and what it cools to
# (transparent, not col.backdrop) shows in `gone` and `no-backdrop`.
# ASSUMED (the design): the fold keeps today's timing (sx, sy as functions
# of c, below) and is centred on the window rect. If the shader declares a
# window-rect uniform (a vec4 other than the known ones, or WINRECT=name in
# the environment), it is set to the window in target uv: x, y, w, h, or
# x0, y0, x1, y1 when its comment says x0/x1/min/max (WINRECT_CONV=xywh or
# corners overrides). Without one, scene B's window centre is still what
# the checks expect.
# Exit status: 0 every check passed, 1 a check failed, 2 could not run.
import argparse, os, re, subprocess, sys
import numpy as np
from PIL import Image

ap = argparse.ArgumentParser()
ap.add_argument('--vert', required=True); ap.add_argument('--frag', required=True)
ap.add_argument('--main', required=True, help="the plugin's main.cpp, for the defaults")
ap.add_argument('--render', required=True, help='render.py')
ap.add_argument('--out', required=True)
a = ap.parse_args()
os.makedirs(a.out, exist_ok=True)

EPS = 1.5 / 255    # one 8-bit level and a half
ZERO = 0.5 / 255   # rounds to 0 in the 8-bit target
FRAG = open(a.frag).read()

# --- the uniforms the shader declares ------------------------------------
DECL = {}
for m in re.finditer(r'^\s*uniform\s+(\w+)\s+(\w+)\s*;([^\n]*)', FRAG, re.M):
    DECL[m.group(2)] = (m.group(1), m.group(3))
KNOWN = {'tex', 'hasTex', 'uvOff', 'uvMat', 'res', 't', 'env', 'seed', 'intensity', 'staticAmt', 'split', 'shear',
         'collapse', 'collapseAt', 'backAlpha', 'colGlow', 'colSplitA', 'colSplitB', 'colBack', 'scale'}
winName, winConv = os.environ.get('WINRECT'), os.environ.get('WINRECT_CONV')
if not winName:
    cands = [n for n, (ty, _) in DECL.items() if ty == 'vec4' and n not in KNOWN]
    if len(cands) == 1:
        winName = cands[0]
    elif len(cands) > 1:
        pick = [n for n in cands if re.search(r'win|rect', n, re.I)]
        winName = pick[0] if pick else None
if winName and not winConv:
    winConv = 'corners' if re.search(r'x0|x1|\bmin\b|\bmax\b|corner', DECL.get(winName, ('', ''))[1], re.I) else 'xywh'
unknown = [n for n in DECL if n not in KNOWN and n != winName]
print(f"uniforms: {', '.join(f'{ty} {n}' for n, (ty, _) in DECL.items())}")
print(f"window rect: {f'{winName} ({winConv})' if winName else 'none declared'}")
if unknown:
    print(f"warning: uniforms this check does not know, left at 0: {', '.join(unknown)}")

# --- the defaults, from main.cpp ------------------------------------------
SRC = open(a.main).read()
DEF = {}
for m in re.finditer(r'option\(\s*g_\w+\s*,\s*"plugin:crit_scram:([\w.]+)"\s*,\s*"(?:[^"\\]|\\.)*"\s*,\s*(-?[\d.]+)F?', SRC):
    DEF[m.group(1)] = float(m.group(2))
need = ['intensity', 'static', 'split', 'shear', 'collapse', 'collapse_at', 'backdrop_alpha']
if any(k not in DEF for k in need):
    sys.exit(f"could not read the defaults of {[k for k in need if k not in DEF]} from {a.main}")
print('defaults: ' + ', '.join(f'{k}={DEF[k]:g}' for k in need))
GLOW = np.array([1.0, 0.71, 0.28]); GC = np.minimum(GLOW * 1.6, 1.0)
MAGENTA = (1.0, 0.0, 1.0)
KNOBS = {
    'K0': dict(intensity=0, staticAmt=0, split=0, shear=0, collapse=DEF['collapse'], collapseAt=DEF['collapse_at'],
               backAlpha=DEF['backdrop_alpha']),
    'KD': dict(intensity=DEF['intensity'], staticAmt=DEF['static'], split=DEF['split'], shear=DEF['shear'],
               collapse=DEF['collapse'], collapseAt=DEF['collapse_at'], backAlpha=DEF['backdrop_alpha']),
}

# --- the snapshots --------------------------------------------------------
def rrect_cov(W, H, x, y, w, h, r):
    """coverage of a rounded rectangle at the px centres, antialiased over 1 px"""
    X, Y = np.meshgrid(np.arange(W) + 0.5, np.arange(H) + 0.5)
    cx, cy = x + w / 2, y + h / 2
    qx, qy = np.abs(X - cx) - (w / 2 - r), np.abs(Y - cy) - (h / 2 - r)
    d = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r
    return np.clip(0.5 - d, 0, 1)

class Scene:
    """tex: premultiplied float RGBA, the monitor-sized snapshot (smaller here);
    box: the drawing box in it (x, y, w, h, px); win: the window (surface plus
    border) inside the box, in box px"""
    def __init__(self, name, texW, texH, box, win, shadow, cm=False):
        self.name, self.box, self.win, self.cm = name, box, win, cm
        bx, by, bw, bh = box; wx, wy, ww, wh = win
        tex = np.zeros((texH, texW, 4))
        X, Y = np.meshgrid(np.arange(texW) + 0.5, np.arange(texH) + 0.5)
        ox, oy = bx + wx, by + wy  # the window in the texture
        R = 14.0
        if shadow:  # a soft black shadow, offset (8, 10), under the window
            sx, sy = shadow
            d = rrect_cov(texW, texH, ox + sx - 6, oy + sy - 6, ww + 12, wh + 12, R + 6)
            soft = np.clip(d, 0, 1) * 0.35
            tex[..., 3] = soft
            if cm:
                # blue, as Hyprland's shadow.frag draws it with colour
                # management on: premultiplied in linear light and encoded
                # back, so rgb > a (a 0.1 alpha gives 0.35 blue)
                lin = soft
                tex[..., 2] = np.where(lin <= 0.0031308, 12.92 * lin, 1.055 * np.power(lin, 1 / 2.4) - 0.055)
        cov = rrect_cov(texW, texH, ox, oy, ww, wh, R)
        inner = rrect_cov(texW, texH, ox + 3, oy + 3, ww - 6, wh - 6, R - 3)
        u, v = (X - ox) / ww, (Y - oy) / wh
        body = np.dstack([0.10 + 0.40 * u, 0.50 + 0.30 * v, np.full_like(u, 0.30)])
        alpha = np.ones_like(u)
        strip = (v > 0.58) & (v < 0.78)
        body[strip] = (0.20, 0.60, 0.90); alpha[strip] = 0.5  # straight colour, alpha 0.5
        border = np.array([0.20, 0.80, 0.30])
        col = body * (inner * alpha)[..., None] + border * (cov - inner)[..., None]
        win_a = inner * alpha + (cov - inner)
        # the window over its shadow, premultiplied
        tex[..., :3] = col + tex[..., :3] * (1 - win_a[..., None])
        tex[..., 3] = win_a + tex[..., 3] * (1 - win_a)
        self.u8 = np.clip(np.round(tex * 255), 0, 255).astype('u1')
        self.tex = self.u8.astype('f8') / 255
        self.png = os.path.join(a.out, f'snap-{name}.png')
        Image.fromarray(self.u8, 'RGBA').save(self.png)  # the bytes as they are: premultiplied
        self.W, self.H = bw, bh
        self.ref = self.tex[by:by + bh, bx:bx + bw]  # what the target should show, unfolded
        # where the window's corners are see-through (inside the window rect,
        # outside its rounded outline), in box px
        wc = cov[by:by + bh, bx:bx + bw]
        inwin = np.zeros((bh, bw), bool); inwin[wy:wy + wh, wx:wx + ww] = True
        self.corners = inwin & (wc == 0) & (self.ref[..., 3] == 0)
        self.strip = np.zeros((bh, bw), bool)  # the translucent strip, well inside its edges
        self.strip[wy + int(wh * 0.62):wy + int(wh * 0.74), wx + 6:wx + ww - 6] = True
        self.clear = self.ref[..., 3] == 0  # every px of the box the snapshot leaves clear
        self.centre = (wx + ww / 2, wy + wh / 2)

    def uniforms(self):
        tw, th = self.tex.shape[1], self.tex.shape[0]
        bx, by, bw, bh = self.box; wx, wy, ww, wh = self.win
        u = {'uvOff': (bx / tw, by / th), 'uvMat': (bw / tw, 0, 0, bh / th)}
        if winName:
            if winConv == 'corners':
                u[winName] = (wx / bw, wy / bh, (wx + ww) / bw, (wy + wh) / bh)
            else:
                u[winName] = (wx / bw, wy / bh, ww / bw, wh / bh)
        return u

SCENES = [
    # A: the window is the whole box (no shadow), small, so a glow that is
    # not windowed reaches the box's edge
    Scene('A', 176, 116, (8, 8, 160, 100), (0, 0, 160, 100), None),
    # B: a shadow offset down-right: margins left 12, top 8, right 38, bottom 42
    Scene('B', 260, 210, (30, 25, 200, 150), (12, 8, 150, 100), (8, 10)),
    # C: big enough that the dot (0.002 x 0.004 of the box) covers px centres,
    # so what it cools to can be seen
    Scene('C', 1016, 616, (8, 8, 1000, 600), (0, 0, 1000, 600), None),
    # D: B with its shadow blue and drawn as Hyprland draws one with colour
    # management (rgb > a in it): only `snapshot-cm` is judged on it
    Scene('D', 260, 210, (30, 25, 200, 150), (12, 8, 150, 100), (8, 10), cm=True),
]

# --- the fold the design keeps (the shader's own formulas) -----------------
def smooth(e0, e1, x):
    k = np.clip((x - e0) / (e1 - e0), 0, 1); return k * k * (3 - 2 * k)

def fold(t, kn):
    p = min(max(t, 0), 1); ca = min(max(kn['collapseAt'], 0.05), 1)
    c = smooth(ca, 1, p) if kn['collapse'] > 0 else 0.0
    cy, cx = smooth(0, 0.55, c), smooth(0.45, 1, c)
    return c, 1 + (0.002 - 1) * cx * kn['collapse'], 1 + (0.004 - 1) * cy * kn['collapse']

def bilinear(img, x, y):
    """img sampled at texel coords (x, y), clamp to edge, as GL_LINEAR"""
    H, W = img.shape[:2]
    x0 = np.floor(x - 0.5); y0 = np.floor(y - 0.5); fx = (x - 0.5 - x0)[..., None]; fy = (y - 0.5 - y0)[..., None]
    def at(xx, yy):
        return img[np.clip(yy, 0, H - 1).astype(int), np.clip(xx, 0, W - 1).astype(int)]
    return (at(x0, y0) * (1 - fx) * (1 - fy) + at(x0 + 1, y0) * fx * (1 - fy)
            + at(x0, y0 + 1) * (1 - fx) * fy + at(x0 + 1, y0 + 1) * fx * fy)

def dilate(m, n=1):
    for _ in range(n):
        p = np.pad(m, 1)
        m = p[1:-1, 1:-1] | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:] | p[:-2, :-2] | p[:-2, 2:] | p[2:, :-2] | p[2:, 2:]
    return m

def support(sc, t, kn):
    """the px the folded picture may cover: with no slip or roll (K0) the
    px whose folded sample has alpha, else the box the slips can reach"""
    c, sx, sy = fold(t, kn)
    W, H = sc.W, sc.H; cxp, cyp = sc.centre
    X, Y = np.meshgrid(np.arange(W) + 0.5, np.arange(H) + 0.5)
    qx = cxp / W + (X / W - cxp / W) / sx; qy = cyp / H + (Y / H - cyp / H) / sy
    if kn['intensity'] == 0:
        inside = (qx >= 0) & (qx <= 1) & (qy >= 0) & (qy <= 1)
        bx, by = sc.box[:2]
        al = bilinear(sc.tex[..., 3:4], bx + np.clip(qx, 0, 1) * W, by + np.clip(qy, 0, 1) * H)[..., 0]
        m = inside & (al > ZERO)
    else:  # slip up to 0.11 + 0.006 of the width, roll up to 0.07 of the height (q units)
        sl, rl = 0.13, 0.08
        m = (qx >= -sl) & (qx <= 1 + sl) & (qy >= -rl) & (qy <= 1 + rl)
    return dilate(m, 2 if kn['intensity'] else 1)

# --- rendering ------------------------------------------------------------
env = {k: v for k, v in os.environ.items() if k not in ('WAYLAND_DISPLAY', 'DISPLAY', 'HYPRLAND_INSTANCE_SIGNATURE')}
def render(sc, kname, t, envv=1.0):
    kn = KNOBS[kname]
    u = {'t': t, 'env': envv, 'seed': 0.31, 'hasTex': 1.0, 'colGlow': tuple(GLOW), 'colSplitA': (1.0, 0.28, 0.30),
         'colSplitB': (0.31, 0.85, 0.77), 'colBack': MAGENTA, **kn, **sc.uniforms()}
    tag = f'{sc.name}-{kname}-t{t:.2f}' + (f'-env{envv:g}' if envv != 1 else '')
    out = os.path.join(a.out, tag + '.png')
    cmd = [sys.executable, '-I', a.render, a.vert, a.frag, out, '--size', str(sc.W), str(sc.H), '--tex', sc.png,
           '--bg', '0.5,0.5,0.5']
    for n, v in u.items():
        if n in DECL:
            cmd += ['--u', f"{n}={','.join(f'{x:.9g}' for x in (v if isinstance(v, tuple) else (v,)))}"]
    r = subprocess.run(cmd, env=env, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout + r.stderr); sys.exit(2)
    return tag, np.load(out + '.npy').astype('f8')

FAILS, PASSES = [], {}
def check(name, tag, ok, detail=''):
    PASSES.setdefault(name, [0, 0])
    PASSES[name][0 if ok else 1] += 1
    if not ok:
        FAILS.append(f'FAIL {name} [{tag}]: {detail}')

TIMES = [0.0, 0.25, 0.5, 0.62, 0.7, 0.8, 0.9, 0.97, 1.0, 1.1, 1.25, 1.45, 1.7, 2.0, 3.0]
TIMES_C = [0.5, 0.9, 1.0, 1.1, 1.3, 1.5, 1.7, 2.0]
for sc in SCENES:
    if sc.cm:
        # the picture as Hyprland drew it goes through unchanged, rgb > a
        # and all: a shader that clamps rgb to a (taking the snapshot for
        # premultiplied in the plain sense) pales the shadow
        for t in (0.0, 0.25, 0.5):
            tag, o = render(sc, 'K0', t)
            d = np.abs(o - sc.ref).max(axis=2)
            hot = (sc.ref[..., :3] - sc.ref[..., 3:4]).max(axis=2) > 2 / 255
            check('snapshot-cm', tag, d.max() <= 2 / 255,
                  f'{(d > 2 / 255).sum()} px differ from the snapshot (worst {d.max():.3f}); of its {hot.sum()} px with rgb > a, '
                  f'{(hot & (d > 2 / 255)).sum()} differ (e.g. rgba {o[hot & (d > 2 / 255)][0].round(3) if (hot & (d > 2 / 255)).any() else ""} '
                  f'for {sc.ref[hot & (d > 2 / 255)][0].round(3) if (hot & (d > 2 / 255)).any() else ""})')
        continue
    for kname, kn in KNOBS.items():
        for t in (TIMES_C if sc.name == 'C' else TIMES):
            tag, o = render(sc, kname, t)
            rgb, al = o[..., :3], o[..., 3]
            # premultiplied
            over = (rgb - al[..., None]).max(axis=2)
            bad = (over > EPS) | (al > 1 + EPS) | (o.min(axis=2) < -EPS)
            check('premultiplied', tag, not bad.any(),
                  f'{bad.sum()} px with rgb > a (worst rgb-a {over.max():.3f}, rgba {o.reshape(-1, 4)[over.argmax()].round(3)})')
            # no backdrop tint: magenta = r and b above g
            mag = np.minimum(rgb[..., 0], rgb[..., 2]) - rgb[..., 1]
            check('no-backdrop', tag, not (mag > 0.06).any(),
                  f'{(mag > 0.06).sum()} px tinted toward col.backdrop (worst min(r,b)-g {mag.max():.3f})')
            c, sx, sy = fold(t, kn)
            pre = kname == 'K0' and c == 0
            if pre:
                d = np.abs(o - sc.ref).max(axis=2)
                check('snapshot', tag, d.max() <= 2 / 255,
                      f'{(d > 2 / 255).sum()} px differ from the snapshot (worst {d.max():.3f}; alpha where the snapshot is clear: '
                      f'max {al[sc.clear].max():.3f}; alpha in the translucent strip {np.median(al[sc.strip]):.3f} for {np.median(sc.ref[..., 3][sc.strip]):.3f})')
                check('corners', tag, al[sc.corners].max() <= ZERO and al[sc.clear].max() <= ZERO,
                      f'alpha {al[sc.corners].max():.3f} at the see-through corners, {al[sc.clear].max():.3f} where the snapshot is clear')
            # outside the folded picture: transparent or the glow's own colour
            sup = support(sc, t, kn)
            out_ = ~sup & (al > ZERO)
            glow_err = np.abs(rgb - GC * al[..., None]).max(axis=2)
            notglow = out_ & (glow_err > 2 / 255 + 0.03 * al)
            check('only-glow', tag, not notglow.any(),
                  f'{notglow.sum()} px outside the picture that are not glow (max alpha {al[notglow].max() if notglow.any() else 0:.3f}, '
                  f'e.g. rgba {o[notglow][0].round(3) if notglow.any() else ""})')
            ring = np.zeros_like(sup); ring[0, :] = ring[-1, :] = ring[:, 0] = ring[:, -1] = True
            edge = ring & ~sup & (al > ZERO)
            check('glow-edge', tag, not edge.any(), f'{edge.sum()} px on the target edge with alpha (max {al[edge].max() if edge.any() else 0:.4f})')
            if t >= 1.7:
                check('gone', tag, al.max() <= ZERO, f'{(al > ZERO).sum()} px left with alpha (max {al.max():.3f})')
            if sc.name == 'B' and kname == 'K0' and 1.0 <= t <= 1.25:
                m = al >= 0.5
                if m.any():
                    Y, X = np.nonzero(m); cx_, cy_ = X.mean() + 0.5, Y.mean() + 0.5
                    ok = abs(cx_ - sc.centre[0]) <= 1.5 and abs(cy_ - sc.centre[1]) <= 1.5
                    check('centred', tag, ok and m.sum() < 0.05 * m.size,
                          f'the dot (alpha >= 0.5, {m.sum()} px) centres at ({cx_:.1f}, {cy_:.1f}); the window centre is '
                          f'({sc.centre[0]:.1f}, {sc.centre[1]:.1f}), the box centre ({sc.W / 2:.1f}, {sc.H / 2:.1f})')
                else:
                    check('centred', tag, False, 'no dot: no px with alpha >= 0.5')
    tag, o = render(sc, 'K0', 0.5, 0.5)
    d = np.abs(o - sc.ref * 0.5).max(axis=2)
    check('env', tag, d.max() <= 2 / 255, f'{(d > 2 / 255).sum()} px differ from the snapshot times 0.5 (worst {d.max():.3f})')

# backdrop_alpha set: the dead screen must show, as the shader composites it
# (o += back * (1 - o.a)), so that no-backdrop above can fail
KNOBS['KB'] = dict(KNOBS['K0'], backAlpha=0.5)
sb = SCENES[1]
for t in (0.0, 0.125, 0.25, 0.5):
    tag, o = render(sb, 'KB', t)
    back = np.array([*MAGENTA, 1.0]) * 0.5 * float(smooth(0, 0.25, t))
    want = sb.ref + back * (1 - sb.ref[..., 3:4])
    d = np.abs(o - want).max(axis=2)
    mag = np.minimum(o[..., 0], o[..., 2]) - o[..., 1]
    check('backdrop', tag, d.max() <= 2 / 255 and (t == 0.0 or (mag[sb.clear] > 0.2 * float(smooth(0, 0.25, t))).all()),
          f'{(d > 2 / 255).sum()} px differ from the snapshot over col.backdrop * {back[3]:.3f} (worst {d.max():.3f}); '
          f'magenta where the snapshot is clear: min(r,b)-g {mag[sb.clear].min():.3f}..{mag[sb.clear].max():.3f}')

print()
for n, (p, f) in PASSES.items():
    print(f"{'ok  ' if not f else 'FAIL'} {n}: {p} passed, {f} failed")
# the failures: per check, the renders it failed in and the first in full
for n, (p, f) in PASSES.items():
    mine = [x for x in FAILS if x.split()[1] == n]
    if mine:
        print(f"\n{n} failed in: {', '.join(x[x.index('[') + 1:x.index(']')] for x in mine)}")
        print('  first: ' + mine[0])
print(f"\npictures (over grey), their .npy and the snapshots: {a.out}")
print('RESULT: ' + ('PASS' if not FAILS else f'FAIL ({len(FAILS)} failed checks)'))
sys.exit(1 if FAILS else 0)
