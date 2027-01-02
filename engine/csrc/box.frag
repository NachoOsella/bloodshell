#version 450
#extension GL_EXT_samplerless_texture_functions : require
// Fragment shader for Vulkan (`engine/csrc/gpu_vk.c`).
// Matches `ui/paint.blood` and `ui/effects.blood` on the same pixel centers.
// Only texelFetch reads them, so there is no sampler.
layout(set=0, binding=0) uniform texture2D u_atlas;
layout(set=0, binding=1) uniform texture2D u_ramps;
layout(set=0, binding=2) uniform texture2D u_image;

// The pipeline that empties an area: the same boxes, written as nothing and without blending.
layout(constant_id=0) const bool EMPTY = false;

layout(push_constant) uniform Push {
    vec4 u_mold;
    vec2 u_size;
    float u_mold_radius;
    float _pad;
} pc;

layout(location=0) flat in vec4 shape;
layout(location=1) flat in vec4 color;
layout(location=2) flat in vec4 what;
layout(location=3) flat in vec4 more;
layout(location=4) flat in vec4 span;
layout(location=5) flat in vec4 turn;

layout(location=0) out vec4 result;

float corner(vec2 p, float r) {
    if (p.x > -r && p.y > -r && r > 0.0) return clamp(r + 0.5 - length(p + r), 0.0, 1.0);
    return clamp(0.5 - max(p.x, p.y), 0.0, 1.0);
}

float box(vec2 at, vec4 r, float radius, float border) {
    vec2 half_size = r.zw * 0.5;
    vec2 p = abs(at - r.xy - half_size) - half_size;
    float rad = min(radius, min(half_size.x, half_size.y));
    float c = corner(p, rad);
    return border > 0.0 ? c - corner(p + border, max(rad - border, 0.0)) : c;
}

float pick(float i, float len, float n) {
    float half_n = floor(n * 0.5);
    return i <= half_n ? i : i >= len - half_n ? i - len + n : half_n;
}

// A pixel of the image, or nothing outside of it.
vec4 texel(ivec2 p, ivec2 size) {
    return any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, size)) ? vec4(0.0) : texelFetch(u_image, p, 0);
}

void main() {
    if (EMPTY) { result = vec4(0.0); return; }
    vec2 at = gl_FragCoord.xy;
    int kind = int(what.x);
    vec4 src = color;
    float cover = 1.0;
    if (kind == 0) {
        if (what.y >= 0.5 || what.z > 0.0) cover = box(at, shape, what.y, what.z);
    } else if (kind == 1) {
        cover = texelFetch(u_atlas, ivec2(at - shape.xy + more.xy), 0).r;
    } else if (kind == 2) {
        src = texelFetch(u_image, ivec2(at - shape.xy), 0);
    } else if (kind == 3) {
        vec2 i = floor(at - shape.xy);
        ivec2 t = ivec2(vec2(pick(i.x, shape.z, more.y), pick(i.y, shape.w, more.z)) + more.x);
        float hole = span.z > 0.0 && all(greaterThan(at, span.xy)) && all(lessThan(at, span.xy + span.zw)) ? box(at, span, what.y, 0.0) : 0.0;
        cover = texelFetch(u_image, t, 0).a * (1.0 - hole);
    } else if (kind == 4) {
        vec2 p = at - more.xy, d = more.zw - more.xy;
        cover = clamp(what.z * 0.5 - length(p - d * clamp(dot(p, d) / max(dot(d, d), 0.0001), 0.0, 1.0)) + 0.5, 0.0, 1.0);
    } else if (kind == 5) {
        vec2 d = at - more.xy;
        cover = clamp(what.z * 0.5 - abs(length(d) - more.z) + 0.5, 0.0, 1.0);
        float from = more.w, to = what.y;
        float a = atan(d.x, -d.y) / 6.2831853;
        a = (a < 0.0 ? a + 1.0 : a) * 100.0;
        if (!(a >= from && a <= to || a - 100.0 >= from && a - 100.0 <= to || a + 100.0 <= to)) cover = 0.0;
    } else if (kind == 7) {
        ivec2 size = textureSize(u_image, 0);
        vec2 p = at * more.x + more.yz;
        ivec2 i = ivec2(floor(p));
        vec2 f = floor((p - floor(p)) * 256.0 + 0.5) / 256.0;
        src = mix(mix(texel(i, size), texel(i + ivec2(1, 0), size), f.x), mix(texel(i + ivec2(0, 1), size), texel(i + ivec2(1, 1), size), f.x), f.y);
    } else {
        float t = min((floor(at.x) - shape.x) / more.z - more.w, 1.0);
        float mid = shape.y + what.z * 0.5 + max(shape.w - what.z, 0.0) * (1.0 - (more.x + more.y * t));
        float low = what.z > 0.0 ? mid + what.y : shape.y + shape.w;
        cover = clamp(min(at.y + 0.5, low) - max(at.y - 0.5, mid - what.y), 0.0, 1.0);
    }
    if (turn.w >= 0.0) {
        vec2 size = max(span.zw, vec2(1.0));
        vec2 d = at - span.xy - size * 0.5;
        float t = turn.z > 0.0 ? (d.x * turn.x - d.y * turn.y) / turn.z + 0.5 : length(d / size * 2.0);
        src = texelFetch(u_ramps, ivec2(int(clamp(t, 0.0, 1.0) * 255.0 + 0.5), int(turn.w)), 0);
    }
    if (pc.u_mold_radius > 0.0) cover *= box(at, pc.u_mold, pc.u_mold_radius, 0.0);
    result = src * cover * what.w;
}
