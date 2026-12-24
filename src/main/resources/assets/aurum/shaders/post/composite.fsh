#version 150

#include "common.glsl"
#import <aurum:include/tonemap.glsl>
#import <aurum:include/display.glsl>
#import <aurum:include/sky_model.glsl>

// The one composite pass (spec rule 1). It gathers everything in linear light (contact shadows, distance fog,
// light shafts, clouds, bloom, flare) and then applies the single tone curve. Clouds, rays, bloom, shafts and
// contact shadows arrive pre-computed at reduced resolution. Runs after the hand is drawn; the hand has its own
// depth texture so it is never fogged.

uniform int u_LightingDebug;
uniform sampler2D u_Scene;       // gamma-encoded high dynamic range
uniform sampler2D u_Depth;
uniform sampler2D u_HandDepth;
uniform sampler2D u_Clouds;      // half resolution, premultiplied, same encoding as the scene
uniform sampler2D u_Rays;        // quarter resolution, open sky along the line to the sun
uniform sampler2D u_Bloom;       // quarter resolution, linear
uniform sampler2D u_Flare;       // 1x1, visible share of the sun disc
uniform sampler2D u_Volumetric;  // one-third resolution: r sunlit share of the air, g distance covered / range
uniform sampler2D u_Ao;          // half resolution: r ambient occlusion, g distance / range
uniform vec4 u_AoParams;         // x strength, y range (blocks)
uniform vec4 u_Volumetric2;      // x range (blocks), y enclosed (0 open sky .. 1 cave or room), z haze (0..1)

uniform mat4 u_InvProj;
uniform mat4 u_InvView;          // rotation only, view -> world
uniform vec3 u_SunDir;
uniform vec3 u_ShaftColor;       // light the sun or moon adds to lit air
uniform vec4 u_Fog;              // x density per block, y clear zone, z render distance, w cave amount
uniform vec4 u_PixelLight;       // x crisp light reconstruction, y world grid (used by the producer)
uniform vec4 u_Flags;            // x fog on, y edge fade on, z hand depth valid, w Aurum world
uniform vec4 u_Sharpen;          // w detail sharpening
uniform vec4 u_CloudSlab;        // x cloud volume bottom, y top, z high layer height (relative to camera),
                                 // w 0 off, 1 on, 2 on + sharpen edges, 3 on + smooth
uniform vec4 u_SunScreen;        // xy sun position (uv), z width / height, w sun in front of the camera (0..1)
uniform vec4 u_Extras;           // x god rays, y bloom, z flare, w volumetric light strength

in vec2 v_Uv;
out vec4 fragColor;

// Four neighbouring scene reads, fused into this composite. Use the original scene's luminance detail,
// not sharpened bloom/fog/rays, and preserve chromaticity when applying it to the composed image.
vec3 sharpenDetail(vec3 composed, vec3 original, vec2 uv) {
    vec2 px = 1.0 / vec2(textureSize(u_Scene, 0));
    vec4 n = vec4(luminance(texture(u_Scene, uv + vec2(px.x, 0.0)).rgb),
                  luminance(texture(u_Scene, uv - vec2(px.x, 0.0)).rgb),
                  luminance(texture(u_Scene, uv + vec2(0.0, px.y)).rgb),
                  luminance(texture(u_Scene, uv - vec2(0.0, px.y)).rgb));
    float y = luminance(original);
    float lo = min(y, min(min(n.x, n.y), min(n.z, n.w)));
    float hi = max(y, max(max(n.x, n.y), max(n.z, n.w)));
    float contrast = hi - lo;
    // Reject nearly flat/noisy areas and damp high-contrast silhouettes to avoid ringing and crawling edges.
    float adapt = smoothstep(0.008, 0.045, contrast) * (1.0 - smoothstep(0.22, 0.6, contrast));
    float detail = (y - dot(n, vec4(0.25))) * 0.85 * u_Sharpen.w * adapt;
    detail = clamp(detail, -min(0.035, contrast * 0.15), min(0.035, contrast * 0.15));
    float cy = max(luminance(composed), 1e-4);
    return saturate(composed * max((cy + detail) / cy, 0.0));
}

// Distance along the ray to the nearest cloud layer (the cloud volume's entry, or the high layer's plane).
float cloudEntry(vec3 dir) {
    float t = 1e9;
    if (abs(dir.y) > 1e-4) {
        float ta = u_CloudSlab.x / dir.y, tb = u_CloudSlab.y / dir.y;
        float tn = max(min(ta, tb), 0.0), tf = max(ta, tb);
        if (tf > 0.0) t = tn;
        float t2 = u_CloudSlab.z / dir.y;
        if (t2 > 0.0) t = min(t, t2);
    } else if (u_CloudSlab.x <= 0.0 && u_CloudSlab.y >= 0.0) {
        t = 0.0;
    }
    return t;
}

// Volumetric light, upscaled edge-aware. Nearby beams get a compact spatial kernel; distant haze still uses
// the broad 3x3 kernel to hide march jitter. Depth agreement keeps tree silhouettes from borrowing bright
// open-air values behind them.
vec2 volumetricLit(vec2 uv, float dist) {
    vec2 size = vec2(textureSize(u_Volumetric, 0));
    if (u_PixelLight.x > 0.5) {
        // Keep the march's native pixel cells. No bilinear upscale or spatial blur across a shaft boundary.
        vec2 v = texelFetch(u_Volumetric, ivec2(clamp(floor(uv * size), vec2(0.0), size - 1.0)), 0).rg;
        v.r = floor(v.r * 32.0 + 0.5) / 32.0;
        return v;
    }
    vec2 base = floor(uv * size) + 0.5;
    float g = min(dist, u_Volumetric2.x) / u_Volumetric2.x;
    vec2 sum = vec2(0.0);
    float wsum = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 tc = base + vec2(x, y);
            vec2 v = texelFetch(u_Volumetric, ivec2(clamp(tc, vec2(0.0), size - 1.0)), 0).rg;
            vec2 d = abs(tc - uv * size);
            float broad = max(0.0, 1.6 - d.x) * max(0.0, 1.6 - d.y);
            float close = exp(-dot(d, d) * 3.5);
            float spatial = mix(close, broad, smoothstep(8.0, 28.0, dist) * (1.0 - 0.85 * u_Volumetric2.y));
            float depthGate = mix(220.0, 60.0, smoothstep(8.0, 28.0, dist));
            float w = spatial * exp(-abs(v.g - g) * depthGate) + 1e-5;
            sum += v * w;
            wsum += w;
        }
    }
    return sum / wsum;
}

// Contact shadows: one 4x4 block of the half-resolution result (exactly cancels the 4x4 rotation pattern),
// edge-aware on distance so silhouettes never get dark halos.
float contactShadow(vec2 uv, float dist) {
    vec2 size = vec2(textureSize(u_Ao, 0));
    vec2 base = floor(uv * size) - 1.5;
    float g = min(dist / u_AoParams.y, 1.0);
    float sum = 0.0, wsum = 0.0;
    for (int y = 0; y < 4; y++) {
        for (int x = 0; x < 4; x++) {
            vec2 tc = base + vec2(x, y) + 0.5;
            vec2 v = texelFetch(u_Ao, ivec2(clamp(tc, vec2(0.0), size - 1.0)), 0).rg;
            float w = exp(-abs(v.g - g) * 200.0 * max(1.0 - g, 0.05)) + 1e-4;
            sum += v.r * w;
            wsum += w;
        }
    }
    return sum / wsum;
}

float lightRayMask(vec2 uv) {
    if (u_PixelLight.x > 0.5) {
        ivec2 size = textureSize(u_Rays, 0);
        return texelFetch(u_Rays, ivec2(clamp(floor(uv * vec2(size)), vec2(0.0), vec2(size - 1))), 0).r;
    }
    return texture(u_Rays, uv).r;
}

// A subtle lens flare: warm halo, a short horizontal streak, and faint ghosts mirrored through the centre.
vec3 flare(vec2 uv, float vis) {
    vec2 aspect = vec2(u_SunScreen.z, 1.0);
    vec2 s = u_SunScreen.xy;
    vec2 d = (uv - s) * aspect;
    vec3 c = vec3(1.0, 0.72, 0.42) * exp(-length(d) * 9.0) * 0.18;
    c += vec3(1.0, 0.78, 0.55) * exp(-abs(d.y) * 260.0) * exp(-abs(d.x) * 5.0) * 0.10;
    vec2 m = vec2(1.0) - s;
    const vec3 GHOST_COLOR[4] = vec3[](vec3(1.0, 0.55, 0.25), vec3(0.45, 0.85, 0.65), vec3(0.65, 0.45, 1.0), vec3(1.0, 0.75, 0.40));
    const float GHOST_POS[4] = float[](0.35, 0.70, 1.05, 1.40);
    const float GHOST_SIZE[4] = float[](0.045, 0.025, 0.07, 0.11);
    const float GHOST_GAIN[4] = float[](0.05, 0.05, 0.035, 0.025);
    for (int i = 0; i < 4; i++) {
        vec2 g = (uv - mix(s, m, GHOST_POS[i])) * aspect;
        float r = length(g) / GHOST_SIZE[i];
        // Soft disc with a slightly brighter rim, like an aperture ghost.
        float disc = (1.0 - smoothstep(0.75, 1.0, r)) * (0.6 + 0.4 * smoothstep(0.3, 0.95, r));
        c += GHOST_COLOR[i] * disc * GHOST_GAIN[i];
    }
    // Fade toward the screen edges so the ghosts never pop.
    float edge = smoothstep(0.0, 0.12, min(min(s.x, 1.0 - s.x), min(s.y, 1.0 - s.y)) + 0.06);
    return c * vis * edge;
}

void main() {
    vec3 stored = aurum_finite(texture(u_Scene, v_Uv).rgb);
    // Diagnostic views, and places Aurum does not light (other dimensions, underwater), pass through untouched.
    if (u_LightingDebug > 0 || u_Flags.w < 0.5) { fragColor = vec4(stored, 1.0); return; }
    float depth = texture(u_Depth, v_Uv).r;
    bool hand = u_Flags.z > 0.5 && texture(u_HandDepth, v_Uv).r < 1.0;

    vec4 vp = u_InvProj * vec4(v_Uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    vec3 view = vp.xyz / vp.w;
    float dist = depth < 1.0 ? length(view) : 1e9;
    vec3 dir = mat3(u_InvView) * normalize(view);
    vec3 color = aurum_decode(stored);

    if (depth < 1.0 && !hand) {
        // Contact shadows: darken where surfaces meet and under cover, before the air goes over them.
        if (u_AoParams.x > 0.0 && dist < u_AoParams.y) color *= mix(1.0, contactShadow(v_Uv, dist), u_AoParams.x);

        // Distance fog: land dissolves into the sky behind it, so there is depth near the horizon and no seam at
        // the render distance. Nearby terrain stays untouched.
        float horizontal = length(dir.xz) * dist;
        float fog = u_Flags.x > 0.5 ? 1.0 - exp(-max(dist - u_Fog.y, 0.0) * u_Fog.x) : 0.0;
        if (u_Flags.y > 0.5) {
            float edge = smoothstep(u_Fog.z * 0.62, u_Fog.z * 0.97, horizontal);
            fog = 1.0 - (1.0 - fog) * (1.0 - edge * edge);
        }
        if (fog > 0.001) {
            vec3 air = aurum_fogRadiance(dir, u_SunDir);
            air = mix(air, vec3(0.0015), u_Fog.w); // caves: darkness, not sky
            color = mix(color, air, fog);
        }

        // Light shafts: sunlit air along the view glows, shadowed air does not (shadow-map march).
        if (u_Extras.w > 0.0) {
            vec2 vl = volumetricLit(v_Uv, dist);
            float lit = vl.r * vl.g * u_Volumetric2.x;
            float mu = dot(dir, u_SunDir);
            float g = 0.62;
            float phase = (1.0 - g * g) / pow(max(1.0 + g * g - 2.0 * g * mu, 0.05), 1.5);
            color += u_ShaftColor * phase * (1.0 - exp(-lit * 0.0035)) * u_Extras.w;
        }
    }

    bool cloudCovered = false;
    if (!hand) {
        // Clouds go over whatever the ray meets after reaching a cloud layer (sky, or terrain seen from above).
        if (u_CloudSlab.w > 0.5 && dist > cloudEntry(dir) + 0.25) {
            vec4 cl = texture(u_Clouds, v_Uv);
            if (u_CloudSlab.w > 2.5) {
                // Soft clouds: four extra bilinear taps (a 4x4 texel tent) smooth out the ray-march jitter.
                vec2 h = 0.75 / vec2(textureSize(u_Clouds, 0));
                cl = cl * 0.36 + (texture(u_Clouds, v_Uv + h) + texture(u_Clouds, v_Uv + vec2(-h.x, h.y))
                     + texture(u_Clouds, v_Uv + vec2(h.x, -h.y)) + texture(u_Clouds, v_Uv - h)) * 0.16;
            } else if (u_CloudSlab.w > 1.5 && cl.a > 0.0) {
                // Half-resolution blocky clouds: re-steepen the coverage ramp into a one-pixel edge.
                float a = smoothstep(0.12, 0.88, cl.a);
                cl = vec4(cl.rgb * (a / cl.a), a);
            }
            if (cl.a > 0.001) {
                // The sun disc burns through cloud edges instead of being cut into a crescent.
                float burn = smoothstep(3.0, 7.0, max(color.r, max(color.g, color.b)));
                color = mix(color, aurum_decode(cl.rgb / cl.a), min(cl.a, 1.0) * (1.0 - 0.75 * burn));
                cloudCovered = true;
            }
        }
        if (u_Extras.x > 0.0) {
            // Screen-space shafts through gaps in clouds and terrain. A radial average of open sky is 1
            // everywhere, so compare neighbouring angular paths: only real gaps make a shaft.
            float rays = lightRayMask(v_Uv);
            float r = length((v_Uv - u_SunScreen.xy) * vec2(u_SunScreen.z, 1.0));
            vec2 tangent = normalize(vec2(-(v_Uv.y - u_SunScreen.y),
                                          (v_Uv.x - u_SunScreen.x) * u_SunScreen.z) + vec2(1e-5));
            vec2 offset = tangent * (0.018 + 0.045 * r) / vec2(u_SunScreen.z, 1.0);
            float surround = 0.5 * (lightRayMask(clamp(v_Uv + offset, 0.0, 1.0))
                                  + lightRayMask(clamp(v_Uv - offset, 0.0, 1.0)));
            float shaft = max(rays - surround - 0.015, 0.0);
            float openSky = depth >= 1.0 ? 1.0 : 0.0;
            color += u_ShaftColor * pow(shaft, 1.35) * 4.0 * exp(-r * 2.2) * smoothstep(0.02, 0.14, r)
                   * openSky * u_Extras.x;
        }
    }

    // Glow: a wide blur of the scene mixed back in, so bright things spread soft light around them.
    if (u_Extras.y > 0.0) color = mix(color, texture(u_Bloom, v_Uv).rgb * 0.25, clamp(u_Extras.y * 0.30, 0.0, 0.5));
    if (u_Extras.z > 0.0) {
        float vis = texelFetch(u_Flare, ivec2(0), 0).r;
        if (vis > 0.002) color += flare(v_Uv, vis) * u_Extras.z * 2.0;
    }

    vec3 shown = aurum_display(color);
    if (u_Sharpen.w > 0.0 && !hand && !cloudCovered && depth < 1.0) shown = sharpenDetail(shown, stored, v_Uv);
    // One step of dither: smooth sky gradients would otherwise band in 8-bit screenshots and displays.
    float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    fragColor = vec4(shown + (noise - 0.5) / 255.0, 1.0);
}
