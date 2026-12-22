#version 300 es
// hyprland-plugin/tests/tools/example/cross-minsdf.frag
// example: a union of rectangles (a cross), filled, with a centred stroke,
// antialiased over one device pixel. Lengths in logical px; scale given.
precision highp float;
in vec2 v_uv;
out vec4 fragColor;
uniform vec2  res;      // target px
uniform float scale;    // device px per logical px
uniform vec4  rects[3]; // x, y, w, h (logical)
uniform vec4  fillCol;  // straight
uniform vec4  strokeCol;
uniform float width;    // logical

float sdBox(vec2 p, vec4 r) {
    vec2 c = r.xy + r.zw * 0.5, d = abs(p - c) - r.zw * 0.5;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}
void main() {
    vec2  p = v_uv * res / scale;
    float d = 1e9;
    for (int i = 0; i < 3; ++i) d = min(d, sdBox(p, rects[i]));
    float px = 1.0 / scale;
    float fillA   = clamp(0.5 - d / px, 0.0, 1.0) * fillCol.a;
    float strokeA = clamp(0.5 - (abs(d) - width * 0.5) / px, 0.0, 1.0) * strokeCol.a;
    vec4  c = vec4(fillCol.rgb * fillA, fillA);
    c = vec4(strokeCol.rgb * strokeA, strokeA) + c * (1.0 - strokeA);
    fragColor = c;
}
