#version 300 es
// hyprland-plugin/tests/tools/example/cross.frag
// example: a union of rectangles, filled, with a centred stroke round the
// union's outline, antialiased over one device pixel. Lengths in logical px.
// Distance is to the outline's segments (segs), the sign from the rects: a
// min() of per-rect SDFs is wrong inside the union, where it strokes the
// seams between rects (cross-minsdf.frag shows it; compare.py catches it).
precision highp float;
in vec2 v_uv;
out vec4 fragColor;
uniform vec2  res;      // target px
uniform float scale;    // device px per logical px
uniform vec4  rects[3]; // x, y, w, h
uniform vec4  segs[12]; // outline segments x0, y0, x1, y1
uniform int   nSegs;
uniform vec4  fillCol;  // straight
uniform vec4  strokeCol;
uniform float width;

float segDist(vec2 p, vec4 s) {
    vec2 a = s.xy, b = s.zw, ab = b - a;
    float t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-12), 0.0, 1.0);
    return length(p - (a + t * ab));
}
void main() {
    vec2 p = v_uv * res / scale;
    bool inside = false;
    for (int i = 0; i < 3; ++i)
        inside = inside || all(greaterThanEqual(p, rects[i].xy)) && all(lessThan(p, rects[i].xy + rects[i].zw));
    float u = 1e9;
    for (int i = 0; i < 12; ++i)
        if (i < nSegs) u = min(u, segDist(p, segs[i]));
    float d  = inside ? -u : u;
    float px = 1.0 / scale;
    float fillA   = clamp(0.5 - d / px, 0.0, 1.0) * fillCol.a;
    float strokeA = clamp(0.5 - (u - width * 0.5) / px, 0.0, 1.0) * strokeCol.a;
    vec4  c = vec4(fillCol.rgb * fillA, fillA);
    fragColor = vec4(strokeCol.rgb * strokeA, strokeA) + c * (1.0 - strokeA);
}
