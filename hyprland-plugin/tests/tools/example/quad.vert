#version 300 es
// hyprland-plugin/tests/tools/example/quad.vert
in vec2 pos;
in vec2 texcoord;
out vec2 v_uv;
void main() {
    v_uv = texcoord;
    gl_Position = vec4(pos * 2.0 - 1.0, 0.0, 1.0);
}
