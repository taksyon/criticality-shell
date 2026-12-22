// hyprland-plugin/shape/shaders.hpp
#pragma once

// The outline of a declared shape: its border and its shadow, one program.
// The decorations render it into their own framebuffer (one per window and
// monitor, re-rendered only when the cache key changes) and put that on
// screen as a CTexPassElement, as Scram does, so Hyprland's texture shader
// does the final composite and any colour management. This program writes
// sRGB, premultiplied (a shadow the way Hyprland's own shader does it, see
// `tfp`).
//
// The vertices are Scram's kind: attributes `pos` and `texcoord`, both 0..1
// of the target and equal, v_uv.y = 0 being the top row of the stored
// picture (the same orientation as Scram's snapshot). The decorations draw
// a quad round every segment, as far out as the band reaches, on a cleared
// target, not one quad over all of it: every fragment loops over every
// segment, and a fragment far from the outline comes out transparent
// anyway. A shadow with an offset is solid well inside the moved outline;
// its quads also cover that (CritShape::shadowCover). The program gives the
// same answer for a px whichever quad it came from, so they may overlap.
// With a border of no width (thick 0) the decorations don't run mode 0 at
// all (Hyprland draws no border then); the program itself would leave the
// antialiased half px of a cut or curve. Plugin
// shaders reach the driver as given (no #include, no defines.h), so the
// gradient and OkLab code of Hyprland's border.frag/gradient.glsl is
// inlined here. Compile only with createProgram(v, f, true, true): with the
// defaults a failed compile is a RASSERT that takes the session down.
//
// Uniforms. Lengths are px of the segments' own frame times `scale`
// (origin at the surface's top left, y down) unless they say device px.
// The decorations give the segments in device px already, with their
// straight edges on whole px (CritShape::toDevice), and scale = 1: every
// "logical px" below is then a device px too.
//
//   segs          sampler2D, unit of the caller's choice. N x 1, RGBA32F
//                 (GL_RGBA32F, GL_FLOAT, NEAREST, no mipmaps), read with
//                 texelFetch only. Texel i = one straight segment of the
//                 outline, (x0, y0, x1, y1). All contours of the shape, holes
//                 included, in any order and direction: the inside is found
//                 by the even-odd rule over every segment, the distance is
//                 the true distance to the nearest one.
//   nseg          int, segments in use (1..512; texels past it are not read).
//                 0 draws nothing.
//   res           vec2, target size in device px (the vertices' 0..1 is of
//                 it; the program itself reads gl_FragCoord).
//   scale         float, device px per logical px (the monitor's scale).
//   origin        vec2, device px in the target where the window's local
//                 0,0 lies (target top left = 0,0, y down).
//   mode          int: 0 border, 1 shadow, 2 debug (1 device px magenta
//                 line on the outline itself, for `debug`).
//   alpha         float, overall opacity 0..1: the decoration's `a`.
//
// The colour of the border and of the shadow alike, as Hyprland's
// gradient.glsl gives it for both:
//   gradBox       vec4, logical px x, y, w, h: the box the gradient runs
//                 across. Its corners map to Hyprland's v_texcoord 0..1.
//                 Border: the shape's bounds grown by border_size on every
//                 side (the built-in border's newBox). Shadow: those bounds
//                 grown by the border and the range and moved by the
//                 offset (the built-in shadow's fullBox).
//   colInactive   vec4[10], the colours of the window without focus as
//                 OkLabA, straight: CGradientValueData::m_colorsOkLabA as
//                 it is (4 floats a stop, at most 10 stops).
//   nInactive     int, stops in `colInactive` (0..10).
//   angleInactive float, radians, as Hyprland passes it:
//                 (int(m_angle in degrees) % 360) in radians.
//   colActive, nActive, angleActive: the same for the window with focus.
//   fade          float 0..1: 0 inactive, 1 active. The two gradients are
//                 mixed in OkLab at that point, as Hyprland's gradientLerp.
//                 With nActive = 0 the inactive gradient alone is used,
//                 and the other way round. (`active` is a reserved word
//                 in GLSL ES, hence the col prefix.)
//
// Border (mode 0), drawn outside the shape as Hyprland draws its own, in
// general:col.inactive_border / col.active_border:
//   thick         float, device px: round(general:border_size * scale), as
//                 CHyprOpenGLImpl::renderBorder rounds it. Coverage is a
//                 one-device-px ramp at both edges; the inner edge sits on
//                 the outline.
//
// Shadow (mode 1), outside the shape only, as decoration:shadow does it with
// ignore_window on, in decoration:shadow:color_inactive / color (nInactive
// 0 when color_inactive is not set: the one colour whatever the focus):
//   range         float, device px: decoration:shadow:range * scale. <= 0
//                 draws nothing.
//   power         float, decoration:shadow:render_power clamped to 1..4.
//   shadowOff     vec2, px of the segments' frame: decoration:shadow:offset
//                 (times the monitor's scale when the segments are device px).
//   thick         as above: the shadow starts at the border's outer edge,
//                 because Hyprland's shadow box is the window with its
//                 decorations.
//   tfp           vec4 (gamma, cut, scale, alpha): how the colour is
//                 premultiplied. Hyprland's shadow.glsl, when its shaders
//                 have colour management, takes the colour to linear light
//                 by the transfer function of the framebuffer it draws
//                 into, multiplies by alpha there and takes it back, which
//                 makes a translucent coloured shadow far brighter than
//                 rgb * alpha does (and is what its border does not do).
//                 These are that function's numbers as cm_helpers.glsl's
//                 tfLinPow takes them (sRGB: 2.4, 0.0031308, 12.92, 1.055;
//                 a pure power: gamma, 0, 1, 1). gamma 0: plain rgb *
//                 alpha, as Hyprland without colour management
//                 (CritShape::transferOf).
// Shadow alpha at a point = the colour's alpha * `alpha` * ((range - e) /
// range)^power, e being the device-px distance of (point - shadowOff) outside
// the outline grown by thick (so 1 everywhere inside the moved shape); 0
// inside the shape itself, as Hyprland's shadow shader leaves the window's
// box out. `alpha` is multiplied in before the colour is premultiplied, as
// Hyprland does. decoration:shadow:scale and :sharp are not followed.
//
// Cost: every fragment loops over nseg segments (twice for the shadow), one
// texelFetch each; fine for a band that is re-rendered only on a change,
// not for a per-frame full-screen pass.

inline const char* SHAPE_VERT = R"#(#version 300 es
in vec2 pos;
in vec2 texcoord;
out vec2 v_uv;
void main() {
    v_uv = texcoord;
    gl_Position = vec4(pos * 2.0 - 1.0, 0.0, 1.0);
}
)#";

inline const char* SHAPE_FRAG = R"#(#version 300 es
precision highp float;
precision highp int;

in vec2 v_uv;
out vec4 fragColor;

uniform highp sampler2D segs;
uniform int   nseg;
uniform vec2  res;
uniform float scale;
uniform vec2  origin;
uniform int   mode;
uniform float alpha;

uniform float thick;
uniform vec4  gradBox;
uniform vec4  colInactive[10];
uniform int   nInactive;
uniform float angleInactive;
uniform vec4  colActive[10];
uniform int   nActive;
uniform float angleActive;
uniform float fade;

uniform float range;
uniform float power;
uniform vec2  shadowOff;
uniform vec4  tfp;

// signed distance to the outline in logical px, negative inside (even-odd)
float outlineDist(vec2 p) {
    float best   = 1e20;
    bool  inside = false;
    int   n      = min(nseg, 512);
    for (int i = 0; i < n; ++i) {
        vec4  s  = texelFetch(segs, ivec2(i, 0), 0);
        vec2  a  = s.xy;
        vec2  ab = s.zw - s.xy;
        float t  = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-12), 0.0, 1.0);
        vec2  q  = p - (a + t * ab);
        best     = min(best, dot(q, q));
        // half-open in y, so a vertex shared by two segments counts once
        if ((s.y > p.y) != (s.w > p.y)) {
            float x = s.x + (p.y - s.y) * (s.z - s.x) / (s.w - s.y);
            if (p.x < x)
                inside = !inside;
        }
    }
    float d = sqrt(best);
    return inside ? -d : d;
}

// Hyprland's gradient.glsl, inlined: one gradient's colour at a 0..1 point
// of its box, still in OkLabA
vec4 gradAt(vec2 c, vec4 g[10], int len, float angle) {
    if (len <= 0)
        return vec4(0.0);
    if (len < 2)
        return g[0];
    float ang = 0.0;
    if (angle > 4.71) {
        c.y = 1.0 - c.y;
        ang = 6.28 - angle;
    } else if (angle > 3.14) {
        c   = 1.0 - c;
        ang = angle - 3.14;
    } else if (angle > 1.57) {
        c.x = 1.0 - c.x;
        ang = 3.14 - angle;
    } else {
        ang = angle;
    }
    float sine     = sin(ang);
    float progress = (c.y * sine + c.x * (1.0 - sine)) * float(len - 1);
    if (progress >= float(len - 1))
        return g[len - 1];
    int bottom = int(floor(progress));
    int top    = bottom + 1;
    return g[top] * (progress - float(bottom)) + g[bottom] * (float(top) - progress);
}

// OkLabA to sRGB the way Hyprland does it: linear, then a 2.2 gamma
vec4 okLabToSrgb(vec4 lab) {
    float l_ = lab.x + lab.y * 0.3963377774 + lab.z * 0.2158037573;
    float m_ = lab.x + lab.y * (-0.1055613458) + lab.z * (-0.0638541728);
    float s_ = lab.x + lab.y * (-0.0894841775) + lab.z * (-1.2914855480);
    float l  = l_ * l_ * l_;
    float m  = m_ * m_ * m_;
    float s  = s_ * s_ * s_;
    vec3 lin = vec3(l * 4.0767416621 + m * -3.3077115913 + s * 0.2309699292,
                    l * (-1.2684380046) + m * 2.6097574011 + s * (-0.3413193965),
                    l * (-0.0041960863) + m * (-0.7034186147) + s * 1.7076147010);
    return vec4(pow(max(lin, vec3(0.0)), vec3(1.0 / 2.2)), lab.w);
}

// the border's or the shadow's colour at a point: sRGB, straight alpha
vec4 outlineColour(vec2 p) {
    vec2 c = (p - gradBox.xy) / max(gradBox.zw, vec2(1e-6));
    vec4 lab;
    if (nActive <= 0)
        lab = gradAt(c, colInactive, nInactive, angleInactive);
    else if (nInactive <= 0)
        lab = gradAt(c, colActive, nActive, angleActive);
    else
        lab = mix(gradAt(c, colInactive, nInactive, angleInactive), gradAt(c, colActive, nActive, angleActive), clamp(fade, 0.0, 1.0));
    return okLabToSrgb(lab);
}

// Hyprland's shadow.glsl: the colour times its alpha, in linear light when
// there is a transfer function to get there by (tfInvLinPow and tfLinPow
// of cm_helpers.glsl), plainly otherwise
vec3 premultiplied(vec3 rgb, float a) {
    if (tfp.x <= 0.0)
        return rgb * a;
    vec3 c   = max(rgb, vec3(0.0));
    vec3 lin = mix(pow((c + tfp.w - 1.0) / tfp.w, vec3(tfp.x)), c / tfp.z, lessThanEqual(c, vec3(tfp.y * tfp.z))) * a;
    return mix(pow(lin, vec3(1.0 / tfp.x)) * tfp.w - (tfp.w - 1.0), lin * tfp.z, lessThanEqual(lin, vec3(tfp.y)));
}

void main() {
    fragColor = vec4(0.0);
    if (nseg <= 0 || scale <= 0.0)
        return;
    // the fragment's own centre, exactly (v_uv * res is the same point but
    // for the interpolation's rounding, which would leave a 0.999 on what
    // should be a whole pixel): row 0 of the target is v_uv.y = 0
    vec2 p = (gl_FragCoord.xy - origin) / scale;

    if (mode == 1) {
        // cut out where the window itself is, with the same one-px ramp as
        // the border, so the edge does not alias where no border covers it
        float own = clamp(0.5 + outlineDist(p) * scale, 0.0, 1.0);
        if (range <= 0.0 || own <= 0.0)
            return;
        float e = outlineDist(p - shadowOff) * scale - thick;
        if (e >= range)
            return;
        vec4  col = outlineColour(p);
        float k   = pow(clamp((range - max(e, 0.0)) / range, 0.0, 1.0), power);
        float a   = clamp(col.a * alpha * k * own, 0.0, 1.0);
        if (a <= 0.0)
            return;
        fragColor = vec4(premultiplied(col.rgb, a), a);
        return;
    }

    float px = outlineDist(p) * scale;
    if (mode == 2) {
        float a = clamp(1.0 - abs(px), 0.0, 1.0) * alpha;
        fragColor = vec4(a, 0.0, a, a);
        return;
    }

    float cov = clamp(0.5 - (px - thick), 0.0, 1.0) * clamp(0.5 + px, 0.0, 1.0);
    if (cov <= 0.0)
        return;
    vec4  col = outlineColour(p);
    float a   = clamp(col.a * cov * alpha, 0.0, 1.0);
    fragColor = vec4(col.rgb * a, a);
}
)#";
