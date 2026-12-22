# hyprland-plugin/tests/tools/compare.py
# Compare two renders, numerically.
#   glsl.sh compare A B [--diff DIFF.png] [--max-tol 0.02] [--mean-tol 0.002]
# (or python -I with numpy and Pillow on your own)
# A and B are .npy (float premultiplied RGBA, as render.py/refraster.py
# write) or PNGs (straight RGBA 8-bit, premultiplied here). Prints max and
# mean absolute error per channel and overall, the count of pixels off by
# more than 1/255, and the worst pixel. DIFF.png: |A-B| per channel, scaled
# so the worst error is white (and red where alpha differs). Exit 0 if
# within both tolerances, 1 if not, 2 on a size mismatch.
import sys, argparse, numpy as np
from PIL import Image
def load(p):
    if p.endswith('.npy'): return np.load(p).astype('f8')
    a = np.asarray(Image.open(p).convert('RGBA'), dtype='f8') / 255
    a[..., :3] *= a[..., 3:4]; return a
ap = argparse.ArgumentParser(); ap.add_argument('a'); ap.add_argument('b'); ap.add_argument('--diff')
ap.add_argument('--max-tol', type=float, default=0.02); ap.add_argument('--mean-tol', type=float, default=0.002)
o = ap.parse_args(); A, B = load(o.a), load(o.b)
if A.shape != B.shape: print(f'size mismatch {A.shape} vs {B.shape}'); sys.exit(2)
D = np.abs(A - B); mx, mn = D.max(), D.mean()
print('channel  max      mean')
for i, c in enumerate('RGBA'): print(f'{c}        {D[..., i].max():.5f}  {D[..., i].mean():.6f}')
w = np.unravel_index(D.max(axis=2).argmax(), D.shape[:2])
print(f'overall  {mx:.5f}  {mn:.6f}   pixels off >1/255: {(D.max(axis=2) > 1/255).sum()} of {D.shape[0]*D.shape[1]}   worst at x={w[1]} y={w[0]}: {A[w].round(4)} vs {B[w].round(4)}')
if o.diff:
    s = D / max(mx, 1e-9); img = np.dstack([np.maximum(s[..., :3].max(axis=2), s[..., 3]), s[..., :3].max(axis=2), s[..., :3].max(axis=2)])
    Image.fromarray((img * 255).astype('u1'), 'RGB').save(o.diff); print('diff:', o.diff)
sys.exit(0 if mx <= o.max_tol and mn <= o.mean_tol else 1)
