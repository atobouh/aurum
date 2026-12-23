// The single display transform, applied once to the finished scene.
//
// Curve: T. Lottes, "Advanced Techniques and Optimization of HDR Color Pipelines" (GDC 2016), with the gentle
// parameters stylised Minecraft packs use (mid grey stays put, a soft shoulder), so block textures keep their
// own colours and only the highlights compress. Very bright values then drain toward white, as on film.

uniform vec4 u_Tone;          // x curve (0 Aurum, 1 Photon-style, 2 off), y exposure, z contrast, w vibrance
uniform vec4 u_Balance;       // rgb white balance, w saturation

vec3 aurum_lottesCurve(vec3 x, float a, float d, float hdrMax, float midIn, float midOut) {
    float ad = a * d;
    float maxA = pow(hdrMax, a), maxAD = pow(hdrMax, ad);
    float midA = pow(midIn, a), midAD = pow(midIn, ad);
    float denom = (maxAD - midAD) * midOut;
    float b = (-midA + maxA * midOut) / denom;
    float c = (maxAD * midA - maxA * midAD * midOut) / denom;
    return pow(x, vec3(a)) / (pow(x, vec3(ad)) * b + c);
}

vec3 aurum_toSrgb(vec3 c) {
    return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, c * 12.92, vec3(lessThan(c, vec3(0.0031308))));
}

vec3 aurum_display(vec3 hdr) {
    hdr = max(hdr * u_Balance.rgb * u_Tone.y, vec3(0.0));
    vec3 c;
    if (u_Tone.x < 0.5) {
        float lum = dot(hdr, vec3(0.2126, 0.7152, 0.0722));
        c = aurum_toSrgb(clamp(aurum_lottesCurve(hdr, 1.17 * u_Tone.z, 1.0, 8.0, 0.25, 0.25), 0.0, 1.0));
        // Path to white: the sun, lava and glints lose colour as they approach the top.
        c = mix(c, vec3(1.0), smoothstep(1.6, 11.0, lum));
    } else if (u_Tone.x < 1.5) {
        // Punchier, per-channel in Rec. 2020 with Photon's parameters (licence: licenses/PHOTON_LICENSE.txt).
        vec3 r = vec3(dot(hdr, vec3(0.6274, 0.3293, 0.0433)), dot(hdr, vec3(0.0691, 0.9195, 0.0114)),
                      dot(hdr, vec3(0.0164, 0.0880, 0.8956)));
        vec3 x = clamp(aurum_lottesCurve(r, 1.5 * u_Tone.z, 0.91, 8.0, 0.26, 0.32), 0.0, 1.0);
        x = vec3(dot(x, vec3(1.6605, -0.5876, -0.0728)), dot(x, vec3(-0.1246, 1.1329, -0.0083)),
                 dot(x, vec3(-0.0182, -0.1006, 1.1187)));
        c = pow(clamp(x, 0.0, 1.0), vec3(1.0 / 2.2));
    } else {
        c = aurum_toSrgb(clamp(hdr, 0.0, 1.0));
    }
    float grey = dot(c, vec3(0.2126, 0.7152, 0.0722));
    // Vibrance lifts muted colours more than ones that are already strong, so nothing turns neon.
    float sat = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
    float amount = u_Balance.w * (1.0 + (u_Tone.w - 1.0) * (1.0 - sat));
    return clamp(mix(vec3(grey), c, amount), 0.0, 1.0);
}
