# hyprland-plugin/tests/tools/render.py
# Offscreen render of a plugin shader pair (run through glsl.sh render).
# The quad is Scram's: attributes `pos` and `texcoord`, both 0..1, drawn as a
# triangle strip over the whole target (Scram.cpp ensureProgram/shade). If
# the vertex shader declares `uniform mat3 proj`, it gets the matrix taking
# pos 0..1 to clip space (ASSUMED stand-in: Hyprland's own proj maps monitor
# pixels, see CHyprOpenGLImpl; set --u proj=... to override).
# Uniforms filled automatically when declared and not given: res (target px),
# scale, tex (unit 0). PNG row 0 = v_uv.y 0 (Hyprland's top), as Scram.
# Output: straight RGBA PNG of the premultiplied result (alpha kept), or
# composited over --bg. Writes OUT.png and prints the size.
import sys, argparse, numpy as np, moderngl
from PIL import Image

ap = argparse.ArgumentParser()
ap.add_argument('vert'); ap.add_argument('frag'); ap.add_argument('out')
ap.add_argument('--size', nargs=2, type=float, required=True, help='logical px')
ap.add_argument('--scale', type=float, default=1.0)
ap.add_argument('--u', action='append', default=[], help='name=v[,v...]')
ap.add_argument('--tex', help='image bound to unit 0 (row 0 = uv.y 0)')
ap.add_argument('--bg', help='r,g,b in 0..1: composite the premultiplied result over it')
ap.add_argument('--premult-out', action='store_true', help='write the premultiplied RGBA as is')
a = ap.parse_args()

def gl330(src):  # GLSL ES 3.00 -> desktop 3.30 core for the EGL desktop context
    lines = src.split('\n')
    if lines[0].strip() == '#version 300 es':
        lines[0] = '#version 330 core'
    return '\n'.join(lines)

W = max(1, round(a.size[0] * a.scale)); H = max(1, round(a.size[1] * a.scale))
ctx = moderngl.create_standalone_context(backend='egl')
prog = ctx.program(vertex_shader=gl330(open(a.vert).read()), fragment_shader=gl330(open(a.frag).read()))
given = {}
for s in a.u:
    n, v = s.split('=', 1); vals = [float(x) for x in v.split(',')]
    given[n] = vals[0] if len(vals) == 1 else tuple(vals)
auto = {'res': (float(W), float(H)), 'scale': a.scale, 'tex': 0,
        'proj': (2, 0, 0, 0, 2, 0, -1, -1, 1)}  # column-major mat3: clip = 2*pos-1
for n, v in {**auto, **given}.items():
    if n in prog:
        if isinstance(v, tuple):  # vectors, matrices (column-major) and arrays: raw floats
            prog[n].write(np.array(v, dtype='f4').tobytes())
        else:  # scalars; int/bool/sampler uniforms take the value as an int
            try:
                prog[n].value = v
            except Exception:
                prog[n].value = int(v)
    elif n in given:
        print(f'warning: uniform {n} not active in the program', file=sys.stderr)
for n in prog:
    m = prog[n]
    if isinstance(m, moderngl.Uniform) and n not in given and n not in auto:
        print(f'note: uniform {n} left at 0', file=sys.stderr)
if a.tex:
    img = Image.open(a.tex).convert('RGBA')
    t = ctx.texture(img.size, 4, img.tobytes()); t.use(0)
quad = np.array([0, 0, 0, 0, 0, 1, 0, 1, 1, 0, 1, 0, 1, 1, 1, 1], dtype='f4')
attrs = [n for n in ('pos', 'texcoord') if n in prog]
fmt = ' '.join('2f' if n in attrs else '2x4' for n in ('pos', 'texcoord'))
vao = ctx.vertex_array(prog, [(ctx.buffer(quad), fmt, *attrs)])
fbo = ctx.framebuffer(color_attachments=[ctx.texture((W, H), 4, dtype='f4')]); fbo.use()
fbo.clear(0, 0, 0, 0)
vao.render(moderngl.TRIANGLE_STRIP)
px = np.frombuffer(fbo.read(components=4, dtype='f4'), dtype='f4').reshape(H, W, 4)
np.save(a.out + '.npy', px)  # exact float premultiplied RGBA, for compare.py
if a.bg:
    bg = np.array([float(x) for x in a.bg.split(',')], dtype='f4')
    rgb = px[..., :3] + bg * (1 - px[..., 3:4]); out = np.dstack([rgb, np.ones((H, W, 1), 'f4')])
elif a.premult_out:
    out = px
else:
    al = px[..., 3:4]; out = np.dstack([np.where(al > 0, px[..., :3] / np.maximum(al, 1e-6), 0), al])
Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype('u1'), 'RGBA').save(a.out)
print(f"renderer: {ctx.info['GL_RENDERER']}", file=sys.stderr)
print(f'{a.out}: {W}x{H} (premultiplied float data in {a.out}.npy)')
