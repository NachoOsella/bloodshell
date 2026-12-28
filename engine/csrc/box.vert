#version 450
// Instanced 2D box vertex shader for Vulkan (`engine/csrc/gpu_vk.c`).
// Recompile into `vk_shaders.h` with:
//   glslc -Os -fshader-stage=vert engine/csrc/box.vert -o /tmp/v.spv && spirv-opt -Os --strip-debug /tmp/v.spv -o /tmp/v.spv
layout(location=0) in vec4 a_quad;
layout(location=1) in vec4 a_shape;
layout(location=2) in vec4 a_color;
layout(location=3) in vec4 a_what;
layout(location=4) in vec4 a_more;
layout(location=5) in vec4 a_span;
layout(location=6) in vec4 a_turn;

layout(push_constant) uniform Push {
    vec4 u_mold;
    vec2 u_size;
    float u_mold_radius;
    float _pad;
} pc;

layout(location=0) flat out vec4 shape;
layout(location=1) flat out vec4 color;
layout(location=2) flat out vec4 what;
layout(location=3) flat out vec4 more;
layout(location=4) flat out vec4 span;
layout(location=5) flat out vec4 turn;

void main() {
    vec2 at = a_quad.xy + a_quad.zw * vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1);
    gl_Position = vec4(at.x / pc.u_size.x * 2.0 - 1.0, at.y / pc.u_size.y * 2.0 - 1.0, 0.0, 1.0);
    shape = a_shape;
    color = a_color;
    what = a_what;
    more = a_more;
    span = a_span;
    turn = a_turn;
}
