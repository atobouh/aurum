// The Aurum sky: a gradient from zenith to horizon, warmer toward the sun, with a glow around it. The colours are
// chosen per time of day on the CPU (director/Atmosphere.java), so one call costs a few multiplies and no texture
// reads. Linear radiance.

uniform vec4 u_Sky[4]; // 0: zenith, rain. 1: horizon, golden hour. 2: horizon toward the sun. 3: glow around the sun

float aurum_cosToSun(vec3 dir, vec3 sunDir) {
    float lh = dot(dir.xz, dir.xz);
    float ls = dot(sunDir.xz, sunDir.xz);
    return (lh > 1e-8 && ls > 1e-8) ? dot(dir.xz, sunDir.xz) * inversesqrt(lh * ls) : 1.0;
}

// The gradient without the glow: the colour of the air in a direction.
vec3 aurum_skyGradient(vec3 dir, vec3 sunDir) {
    float toward = 0.5 + 0.5 * aurum_cosToSun(dir, sunDir);
    vec3 horizon = mix(u_Sky[1].rgb, u_Sky[2].rgb, toward * toward * toward);
    float up = max(dir.y, 0.0);
    float t = 1.0 - up;
    t *= t;
    return mix(u_Sky[0].rgb, horizon, t * t);
}

vec3 aurum_skyRadiance(vec3 dir, vec3 sunDir) {
    vec3 c = aurum_skyGradient(dir, sunDir);
    // Below the horizon the horizon colour continues, only a little deeper: no grey band under the land.
    c *= 1.0 - 0.18 * smoothstep(0.0, 0.45, -dir.y);
    float s = max(dot(dir, sunDir), 0.0);
    float s4 = s * s * s * s;
    return c + u_Sky[3].rgb * (s4 * s4 * 0.45 + s4 * s * 0.10);
}

// What distant land fades into: the air just above the horizon in that direction.
vec3 aurum_fogRadiance(vec3 dir, vec3 sunDir) {
    vec3 d = vec3(dir.x, max(dir.y, 0.015), dir.z);
    float s = max(dot(dir, sunDir), 0.0);
    float s4 = s * s * s * s;
    return aurum_skyGradient(d, sunDir) + u_Sky[3].rgb * s4 * s4 * 0.30;
}
