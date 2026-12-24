// Colour space of the scene buffer. Everything drawn into the world stays in high dynamic range: linear radiance
// stored gamma-encoded (values above 1 are kept by the float buffer). Gamma encoding lets vanilla's own draws
// (particles, lines, other mods) blend and read correctly next to Aurum's. The one tone curve runs in the
// composite pass (include/display.glsl).

vec3 aurum_encode(vec3 linearRadiance) {
    return pow(max(linearRadiance, vec3(0.0)), vec3(1.0 / 2.2));
}
// The float buffer keeps invalid values that an 8-bit one silently dropped, and some GPUs produce them (e.g. from a
// zero-length normalize). One bad pixel would spread through bloom, so the post passes drop it.
vec3 aurum_finite(vec3 c) {
    return mix(c, vec3(0.0), bvec3(isnan(c.r) || isinf(c.r), isnan(c.g) || isinf(c.g), isnan(c.b) || isinf(c.b)));
}
vec3 aurum_decode(vec3 stored) {
    return pow(max(stored, vec3(0.0)), vec3(2.2));
}
