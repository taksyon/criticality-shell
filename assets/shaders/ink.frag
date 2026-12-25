// assets/shaders/ink.frag
// The PDF reader's reading modes (modules/pdf), laid over a page image
// as it is drawn: the page is rendered once, and a mode costs nothing but
// this. Compiled to ink.frag.qsb by tools/gen-shaders.py.
//   mode 0  as printed
//   mode 1  dark: lightness turned over, hue and saturation kept (so a red
//           line stays red), then laid between paper and ink
//   mode 2  sepia: warm paper, brown ink
//   mode 3  high contrast, black on white
//   mode 4  high contrast, white on black
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float mode;
    vec4 paper;
    vec4 ink;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 s = texture(source, qt_TexCoord0);
    vec3 c = s.a > 0.0 ? s.rgb / s.a : s.rgb;
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    vec3 o = c;
    if (mode > 0.5 && mode < 1.5) {
        // HSL lightness is (max + min) / 2: moving every channel by
        // 1 - max - min turns it over and leaves hue and saturation be
        float hi = max(c.r, max(c.g, c.b));
        float lo = min(c.r, min(c.g, c.b));
        vec3 t = clamp(c + (1.0 - hi - lo), 0.0, 1.0);
        o = mix(paper.rgb, ink.rgb, t);
    } else if (mode > 1.5 && mode < 2.5) {
        vec3 sep = vec3(dot(c, vec3(0.393, 0.769, 0.189)), dot(c, vec3(0.349, 0.686, 0.168)), dot(c, vec3(0.272, 0.534, 0.131)));
        o = mix(vec3(0.22, 0.14, 0.07), vec3(0.96, 0.91, 0.80), clamp(sep / vec3(1.351, 1.203, 0.937), 0.0, 1.0));
    } else if (mode > 2.5) {
        // a steep curve, not a hard threshold: anti-aliased edges stay
        // smooth, greys and faint print go one way or the other
        float k = smoothstep(0.45, 0.75, l);
        o = vec3(mode > 3.5 ? 1.0 - k : k);
    }
    fragColor = vec4(o, 1.0) * s.a * qt_Opacity;
}
