#version 150

#include "common.glsl"
#import <aurum:include/tonemap.glsl>

// Bloom, step 1: full resolution to 1/4 in one pass (four bilinear taps cover the 4x4 block), in linear light.
// The whole scene goes in (no threshold): in high dynamic range the sun, sky and lamps are many times brighter
// than land, so their glow dominates by itself. Each tap is weighted by 1 / (1 + brightness) so single hot
// pixels cannot flicker (Karis average).

uniform sampler2D u_Scene;
uniform vec2 u_Texel;      // full-resolution texel size

in vec2 v_Uv;
out vec4 fragColor;

vec3 tap(vec2 o, out float w) {
    vec3 c = min(aurum_decode(aurum_finite(texture(u_Scene, v_Uv + o * u_Texel).rgb)), vec3(24.0));
    w = 1.0 / (1.0 + 0.25 * max(c.r, max(c.g, c.b)));
    return c * w;
}

void main() {
    float w0, w1, w2, w3;
    vec3 c = tap(vec2(-1.0, -1.0), w0) + tap(vec2(1.0, -1.0), w1) + tap(vec2(-1.0, 1.0), w2) + tap(vec2(1.0, 1.0), w3);
    fragColor = vec4(c / (w0 + w1 + w2 + w3), 1.0);
}
