// hyprland-plugin/shader.hpp
#pragma once

// The SCRAM close, one fragment shader. uv is the window's own box, 0..1
// with y down (the snapshot is stored top-down, as Hyprland draws it).
//
// Three acts over `t` (0..1 across the burst, held past 1):
//   interference  the picture loses lock: bands slip sideways, the frame
//                 jumps, channels part, static rises
//   shutdown      from `collapseAt` the tube powers off: the picture
//                 folds into a bright horizontal trace, the trace into a dot
//   afterglow     the dot cools in the phosphor colour while the overlay
//                 holds, until the window is really gone and `env` falls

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
uniform float hasTex;
uniform vec2  uvOff;     // window uv -> snapshot uv: uvOff + uvMat * uv
uniform mat2  uvMat;
uniform vec2  res;       // target size, px
uniform float t;         // elapsed / duration, keeps climbing while held
uniform float env;       // 1 through burst and hold, to 0 over the fade
uniform float seed;

uniform float intensity;
uniform float staticAmt;
uniform float split;
uniform float shear;
uniform float collapse;
uniform float collapseAt;
uniform float backAlpha;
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

vec3 pic(vec2 q) {
    if (hasTex < 0.5)
        return colBack;
    q = clamp(q, vec2(0.0), vec2(1.0));
    return texture(tex, uvOff + uvMat * q).rgb;
}

void main() {
    vec2  uv = v_uv;
    float p  = clamp(t, 0.0, 1.0);
    float ca = clamp(collapseAt, 0.05, 1.0);

    // disturbance: ramps in over the first act, full through the shutdown
    float d = smoothstep(0.0, ca * 0.7, p) * intensity;

    // the picture changes in jumps, not smoothly: 30 steps a burst
    float stepN = floor(t * 30.0);

    // horizontal hold slipping: bands of random height, a few thrown sideways
    float bandH = mix(0.015, 0.09, h11(stepN + 3.0));
    float band  = floor((uv.y + h11(stepN) * 0.3) / bandH);
    float pick  = h21(vec2(band, stepN));
    float slip  = step(1.0 - 0.45 * shear * min(d, 1.0), pick) * (h21(vec2(stepN, band + 9.0)) - 0.5) * 0.22 * d;
    // and the whole picture wavers, as a tube losing sync does
    slip += sin(uv.y * 26.0 + t * 41.0 + seed) * 0.006 * d * shear;

    // vertical hold: now and then the frame rolls a little
    float roll = step(0.72, h11(stepN + 11.0)) * (h11(stepN + 17.0) - 0.5) * 0.14 * d;

    // the shutdown: fold to a trace, then the trace to a dot
    float c  = collapse > 0.0 ? smoothstep(ca, 1.0, p) : 0.0;
    float cy = smoothstep(0.0, 0.55, c);
    float cx = smoothstep(0.45, 1.0, c);
    float sy = mix(1.0, 0.004, cy * collapse);
    float sx = mix(1.0, 0.002, cx * collapse);

    vec2 q = uv - 0.5;
    q.y /= sy;
    q.x /= sx;
    q += 0.5;
    q.x += slip;
    q.y += roll;

    bool inside = q.x >= 0.0 && q.x <= 1.0 && q.y >= 0.0 && q.y <= 1.0;

    // channels part: one fringe either way, coloured
    float sp  = split * 0.018 * d;
    vec3  mid = pic(q);
    vec3  lo  = pic(q - vec2(sp, 0.0));
    vec3  hi  = pic(q + vec2(sp, 0.0));
    vec3  col = vec3(lo.r, mid.g, hi.b);
    col += colSplitA * max(lo - mid, 0.0).r * 0.6 * split;
    col += colSplitB * max(hi - mid, 0.0).b * 0.6 * split;

    // static, on a 2 px grid so it reads at any scale, rising to the end
    vec2  cell = floor(uv * res / 2.0);
    float n    = h21(cell + stepN * 7.31);
    col = mix(col, vec3(n), staticAmt * min(d, 1.0) * (0.15 + 0.6 * p));

    // a raster: every other line a touch darker
    col *= 1.0 - 0.18 * min(d, 1.0) * step(0.5, fract(uv.y * res.y / 3.0));

    // folding up, the picture burns brighter and takes the phosphor's hue
    float burn = cy * collapse;
    col = mix(col, colGlow * (0.4 + col), burn * 0.45) * (1.0 + 1.4 * burn);

    vec3  outCol = colBack;
    float outA   = backAlpha * smoothstep(0.0, 0.25, p);
    if (inside) {
        outCol = col;
        outA   = 1.0;
    }

    // the dot lingers after the burst, cooling
    float cool = clamp(1.0 - max(t - 1.0, 0.0) * 1.6, 0.0, 1.0);

    // the trace and the dot glow past their own edge
    if (collapse > 0.0 && c > 0.0) {
        vec2  px   = (uv - 0.5) * res;
        float halfW = max(sx * res.x * 0.5, 1.0);
        float dx   = max(abs(px.x) - halfW, 0.0);
        float r    = length(vec2(dx, px.y));
        float glow = exp(-r / (3.0 + 10.0 * cx)) * (0.4 + 0.6 * c) * collapse * cool;
        outCol = mix(outCol, colGlow * 1.6, clamp(glow, 0.0, 1.0));
        outA   = max(outA, clamp(glow, 0.0, 1.0));
    }

    // the dot itself: phosphor, cooling to the backdrop
    float gone = collapse > 0.0 ? smoothstep(0.97, 1.0, c) : 0.0;
    if (inside && gone > 0.0)
        outCol = mix(outCol, mix(colBack, colGlow * 1.6, cool), gone);

    fragColor = vec4(outCol * outA, outA) * env;
}
)#";
