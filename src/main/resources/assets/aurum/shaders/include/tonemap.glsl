// Colour space of the scene buffer. Everything drawn into the world stays in high dynamic range: linear radiance
// stored gamma-encoded (values above 1 are kept by the float buffer). Gamma encoding lets vanilla's own draws
// (particles, lines, other mods) blend and read correctly next to Aurum's. The one tone curve runs in the
// composite pass (include/display.glsl).

vec3 aurum_encode(vec3 linearRadiance) {
    return pow(max(linearRadiance, vec3(0.0)), vec3(1.0 / 2.2));
}
vec3 aurum_decode(vec3 stored) {
    return pow(max(stored, vec3(0.0)), vec3(2.2));
}
