// hyprland-plugin/shader.hpp
#pragma once

// The SCRAM close, one fragment shader. uv is the effect's drawing box, 0..1
// with y down (the snapshot is stored top-down, as Hyprland draws it): the
// window as it was drawn, border, shadow and group bar included. `win` is
// the window itself (surface and border) inside that box, so the fold, the
// slips and the glow centre on the window, not on a lopsided shadow.
//
// Everything is premultiplied rgba, the snapshot's own alpha kept: what is
// see-through in the window (rounded corners, a translucent terminal, the
// shadow) stays see-through, and outside the picture nothing is drawn at
// all. The real window is hidden while this plays (Scram.cpp), so only
// this copy of it is seen, over whatever is behind. The effect never adds
// colour past alpha (Hyprland's colour-management shaders un-premultiply);
// only where the snapshot itself has rgb > a (Hyprland's shadow under
// colour management) is that kept, so the first frame is the window as
// it was.
//
// Three acts over `t` (0..1 across the burst, held past 1):
//   interference  the picture loses lock: bands slip sideways, the frame
//                 jumps, channels part, static rises
//   shutdown      from `collapseAt` the tube powers off: the picture
//                 folds into a bright horizontal trace, the trace into a dot
//   afterglow     the dot cools in the phosphor colour to nothing; `env`
//                 falls over the fade once the window has really gone

inline const char* SCRAM_VERT = R"#(#version 300 es
in vec2 pos;
in vec2 texcoord;
out vec2 v_uv;
void main() {
    v_uv = texcoord;
    gl_Position = vec4(pos * 2.0 - 1.0, 0.0, 1.0);
}
)#";

inline const char* SCRAM_FRAG = R"#(#version 300 es
precision highp float;

in vec2 v_uv;
out vec4 fragColor;

uniform sampler2D tex;
uniform vec2  uvOff;     // box uv -> snapshot uv: uvOff + uvMat * uv
uniform mat2  uvMat;
uniform vec4  win;       // the window in the box: uv of its top left, uv size
uniform vec2  res;       // target (box) size, px
uniform float t;         // elapsed / duration, keeps climbing while held
uniform float env;       // 1 through burst and hold, to 0 over the fade
uniform float seed;

uniform float intensity;
uniform float staticAmt;
uniform float split;
uniform float shear;
uniform float collapse;
uniform float collapseAt;
uniform float backAlpha; // the opt-in dead screen; 0 = none
uniform vec3  colGlow;
uniform vec3  colSplitA;
uniform vec3  colSplitB;
uniform vec3  colBack;

float h11(float n) {
    return fract(sin(n * 91.3458 + seed * 17.17) * 47453.5453);
}
float h21(vec2 p) {
    p = fract(p * vec2(233.34, 851.73) + seed);
    p += dot(p, p + 23.45);
    return fract(p.x * p.y);
}

// window uv -> box uv
vec2 box(vec2 q) {
    return win.xy + q * win.zw;
}

// the snapshot at box uv b, premultiplied; what lies off the monitor is not
// in it, so it is nothing rather than its edge smeared
vec4 pic(vec2 b) {
    vec2 s = uvOff + uvMat * clamp(b, vec2(0.0), vec2(1.0));
    if (s.x < 0.0 || s.y < 0.0 || s.x > 1.0 || s.y > 1.0)
        return vec4(0.0);
    return texture(tex, s);
}

void main() {
    vec2  uv = v_uv;
    vec2  wu = (uv - win.xy) / win.zw; // the window's own uv
    vec2  wres = res * win.zw;         // the window's size, px
    float p  = clamp(t, 0.0, 1.0);
    float ca = clamp(collapseAt, 0.05, 1.0);

    // disturbance: ramps in over the first act, full through the shutdown
    float d = smoothstep(0.0, ca * 0.7, p) * intensity;

    // the picture changes in jumps, not smoothly: 30 steps a burst
    float stepN = floor(t * 30.0);

    // horizontal hold slipping: bands of random height, a few thrown sideways
    float bandH = mix(0.015, 0.09, h11(stepN + 3.0));
    float band  = floor((wu.y + h11(stepN) * 0.3) / bandH);
    float pick  = h21(vec2(band, stepN));
    float slip  = step(1.0 - 0.45 * shear * min(d, 1.0), pick) * (h21(vec2(stepN, band + 9.0)) - 0.5) * 0.22 * d;
    // and the whole picture wavers, as a tube losing sync does
    slip += sin(wu.y * 26.0 + t * 41.0 + seed) * 0.006 * d * shear;

    // vertical hold: now and then the frame rolls a little
    float roll = step(0.72, h11(stepN + 11.0)) * (h11(stepN + 17.0) - 0.5) * 0.14 * d;

    // the shutdown: fold to a trace, then the trace to a dot
    float c  = collapse > 0.0 ? smoothstep(ca, 1.0, p) : 0.0;
    float cy = smoothstep(0.0, 0.55, c);
    float cx = smoothstep(0.45, 1.0, c);
    float sy = mix(1.0, 0.004, cy * collapse);
    float sx = mix(1.0, 0.002, cx * collapse);

    vec2 q = wu - 0.5;
    q.y /= sy;
    q.x /= sx;
    q += 0.5;
    q.x += slip;
    q.y += roll;

    vec2 b = box(q);
    bool inside = b.x >= 0.0 && b.x <= 1.0 && b.y >= 0.0 && b.y <= 1.0;

    // channels part: one fringe either way, coloured; each channel from its
    // own sample, covering as much as the most covering of the three
    float sp  = split * 0.018 * d;
    vec4  mid = pic(b);
    vec4  lo  = pic(box(q - vec2(sp, 0.0)));
    vec4  hi  = pic(box(q + vec2(sp, 0.0)));
    float a   = max(mid.a, max(lo.a, hi.a));
    vec3  col = vec3(lo.r, mid.g, hi.b);
    // what the colour may reach: the alpha, or the picture's own colour
    // where Hyprland drew it brighter than its alpha (its shadow, with
    // colour management, is premultiplied in linear light and encoded
    // back, so rgb > a there); that passes through as it was, the effect
    // only never adds colour past it
    vec3  lim = max(vec3(a), col);
    col += colSplitA * max(lo.r - mid.r, 0.0) * 0.6 * split;
    col += colSplitB * max(hi.b - mid.b, 0.0) * 0.6 * split;

    // static, on a 2 px grid so it reads at any scale, rising to the end;
    // only where the picture is (none in a see-through corner)
    vec2  cell = floor(uv * res / 2.0);
    float n    = h21(cell + stepN * 7.31);
    col = mix(col, vec3(n) * a, staticAmt * min(d, 1.0) * (0.15 + 0.6 * p));

    // a raster: every other line a touch darker
    col *= 1.0 - 0.18 * min(d, 1.0) * step(0.5, fract(uv.y * res.y / 3.0));

    // folding up, the picture burns brighter and takes the phosphor's hue
    float burn = cy * collapse;
    col = mix(col, colGlow * (0.4 * a + col), burn * 0.45) * (1.0 + 1.4 * burn);
    col = min(col, lim);

    vec4 o = inside ? vec4(col, a) : vec4(0.0);

    // the dot lingers after the burst, cooling to nothing
    float cool = clamp(1.0 - max(t - 1.0, 0.0) * 1.6, 0.0, 1.0);
    vec3  gc   = min(colGlow * 1.6, vec3(1.0));

    // the trace and the dot glow past their own edge, laid over the picture;
    // windowed so it is gone two px before the box's edge (no faint square),
    // and its tail below half an 8-bit step cut off, so it ends rather than
    // tinting the whole box
    if (collapse > 0.0 && c > 0.0) {
        vec2  px    = (wu - 0.5) * wres;
        float halfW = max(sx * wres.x * 0.5, 1.0);
        float dx    = max(abs(px.x) - halfW, 0.0);
        float r     = length(vec2(dx, px.y));
        float len   = 3.0 + 10.0 * cx;
        vec2  tp    = uv * res;
        float edge  = min(min(tp.x, res.x - tp.x), min(tp.y, res.y - tp.y));
        float reach = max(min(3.0 * len, 0.25 * min(res.x, res.y)), 3.0);
        float g     = exp(-r / len) * (0.4 + 0.6 * c) * collapse * cool * smoothstep(2.0, reach, edge);
        g = clamp(g - 1.0 / 512.0, 0.0, 1.0);
        o = vec4(gc * g, g) + o * (1.0 - g);
    }

    // the dot itself: phosphor, cooling to nothing
    float gone = collapse > 0.0 ? smoothstep(0.97, 1.0, c) : 0.0;
    if (inside && gone > 0.0)
        o = mix(o, vec4(gc, 1.0) * cool, gone);

    // the dead screen, if asked for, under all of it
    vec4 back = vec4(colBack, 1.0) * backAlpha * smoothstep(0.0, 0.25, p);
    o += back * (1.0 - o.a);

    fragColor = o * env;
}
)#";
