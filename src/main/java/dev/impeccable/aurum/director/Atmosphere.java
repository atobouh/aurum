package dev.impeccable.aurum.director;

import dev.impeccable.aurum.config.AurumConfig;

/**
 * The look of the sky and its light, computed once per frame on the CPU and sent as uniforms.
 *
 * <p>0.10.0 replaces the physical sky table and the stack of corrections on top of it with hand-tuned keyframes by
 * sun height, the way the most-loved packs (Complementary, BSL) light their worlds: a warm sun against cool,
 * blue shade, with the sunset and night colours chosen rather than simulated. All values are linear radiance
 * before the single tone curve in the composite pass (docs/research/GOLD_PIPELINE.md).
 */
public final class Atmosphere {
    public static final float[] lightDir = {0, 1, 0};
    /** Direction toward the sun (even at night), world space. */
    public static final float[] sunDir = {0, 1, 0};
    public static final float[] lightColor = new float[3];
    public static final float[] skyAmbient = new float[3];
    public static final float[] skySideToward = new float[3];
    public static final float[] skySideAway = new float[3];
    public static final float[] groundAmbient = new float[3];
    public static final float[] blockLight = new float[3];
    /** Sun or moon light and sky light as the clouds see them. */
    public static final float[] cloudLight = new float[3];
    public static final float[] cloudAmbient = new float[3];
    /** u_Sky: zenith + rain, horizon + golden, horizon toward the sun, glow around the sun. */
    public static final float[] sky = new float[16];
    /** Sun or moon disc radiance. */
    public static final float[] sunDisc = new float[3];

    /** False until the first update with a world. */
    public static boolean ready;
    public static float exposure = 1f;
    public static float minLight;
    public static float sunY;
    public static float rain;
    /** 0..1: how much "golden hour" it is (sun low but up). */
    public static float golden;

    // Keyframes by sun height (sine of elevation): night, twilight, sunset, golden hour, day.
    private static final float[] KEY = {-0.16f, -0.06f, 0.03f, 0.24f, 0.60f};
    private static final float[][] ZENITH = {
            {0.0025f, 0.0042f, 0.012f}, {0.012f, 0.018f, 0.072f}, {0.075f, 0.095f, 0.30f},
            {0.075f, 0.145f, 0.5f}, {0.075f, 0.225f, 0.86f}};
    private static final float[][] HORIZON = {
            {0.0065f, 0.011f, 0.027f}, {0.045f, 0.038f, 0.115f}, {0.46f, 0.21f, 0.25f},
            {0.66f, 0.4f, 0.34f}, {0.37f, 0.66f, 1.22f}};
    private static final float[][] SUNWARD = {
            {0.0065f, 0.011f, 0.027f}, {0.20f, 0.048f, 0.050f}, {1.25f, 0.33f, 0.055f},
            {1.05f, 0.47f, 0.13f}, {0.5f, 0.74f, 1.2f}};
    private static final float[][] GLOW = {
            {0.010f, 0.014f, 0.030f}, {0.10f, 0.025f, 0.020f}, {1.10f, 0.40f, 0.07f},
            {0.55f, 0.28f, 0.09f}, {0.24f, 0.21f, 0.16f}};
    // Direct sunlight. It fades out entirely below the horizon, where the moon takes over.
    private static final float[][] SUN = {
            {0, 0, 0}, {0, 0, 0}, {3.8f, 1.35f, 0.4f}, {4.6f, 2.6f, 1.0f}, {3.3f, 2.75f, 1.9f}};
    private static final float[] MOON = {0.060f, 0.075f, 0.140f};
    // Sky light: what reaches the shade. Deliberately bluer than the sun, which is where the depth comes from.
    private static final float[][] AMBIENT = {
            {0.032f, 0.058f, 0.13f}, {0.085f, 0.085f, 0.170f}, {0.4f, 0.29f, 0.35f},
            {0.38f, 0.32f, 0.44f}, {0.23f, 0.34f, 0.60f}};
    private static final float[][] CLOUD_SUN = {
            {0.018f, 0.022f, 0.042f}, {0.10f, 0.030f, 0.030f}, {1.45f, 0.52f, 0.20f},
            {1.4f, 0.68f, 0.28f}, {1.05f, 0.98f, 0.86f}};
    private static final float[][] CLOUD_SKY = {
            {0.009f, 0.013f, 0.028f}, {0.050f, 0.040f, 0.095f}, {0.26f, 0.17f, 0.29f},
            {0.23f, 0.22f, 0.42f}, {0.42f, 0.52f, 0.74f}};
    private static final float[][] DISC = {
            {0, 0, 0}, {0, 0, 0}, {9.0f, 3.2f, 0.7f}, {12f, 7.5f, 3.0f}, {13f, 11.5f, 9f}};

    private Atmosphere() {}

    public static void update(float rainGradient, float gamma) {
        AurumConfig c = AurumConfig.get();
        sunY = SunState.elevation();
        rain = rainGradient;
        float angle = SunState.angle();
        // Sun direction from the sky angle (0 = noon): rises in +X (east), sets in -X (west).
        float sx = (float) -Math.sin(angle), sy = (float) Math.cos(angle);
        sunDir[0] = sx;
        sunDir[1] = sy;
        sunDir[2] = 0f;
        boolean day = sy > -0.04f;
        lightDir[0] = day ? sx : -sx;
        lightDir[1] = day ? sy : -sy;
        lightDir[2] = 0f;
        golden = smooth(0.50f, 0.12f, sy) * smooth(-0.11f, 0.01f, sy);

        // The Sunset slider scales how far the low-sun colours go from the daytime ones.
        float sunset = c.sunsetIntensity / 100f;
        int i = 0;
        while (i < KEY.length - 2 && sy > KEY[i + 1]) i++;
        float t = smooth(KEY[i], KEY[i + 1], sy);

        float dayness = smooth(-0.08f, 0.22f, sy);
        float sunStrength = c.sunStrength / 100f;
        float ambStrength = c.ambientStrength / 100f;
        float shadeWarm = c.shadeWarmth / 50f;
        // Moonlight fades in once the sun's own light is gone, so the light direction can flip unseen.
        float moon = smooth(-0.05f, -0.12f, sy);
        float sunFade = smooth(-0.035f, 0.025f, sy);

        float[] zen = mix(ZENITH, i, t), hor = mix(HORIZON, i, t), sunward = mix(SUNWARD, i, t), glow = mix(GLOW, i, t);
        float[] direct = mix(SUN, i, t), amb = mix(AMBIENT, i, t);
        float[] cl = mix(CLOUD_SUN, i, t), ca = mix(CLOUD_SKY, i, t), disc = mix(DISC, i, t);
        float g = golden * (sunset - 1f);

        // Rain: flat, grey light and sky; brighter at day than at night.
        float grey = 0.022f + 0.27f * dayness;
        float[] rainSky = {grey * 0.86f, grey * 0.96f, grey * 1.12f};
        float[] rainAmb = {grey * 1.05f, grey * 1.16f, grey * 1.36f};
        float[] sunTint = {1f + 0.10f * g, 1f - 0.04f * g, 1f - 0.20f * g};
        float[] ambTint = {1f + 0.10f * shadeWarm, 1f, 1f - 0.12f * shadeWarm};
        for (int k = 0; k < 3; k++) {
            float d = day ? direct[k] * sunFade : MOON[k] * moon;
            lightColor[k] = lerp(d * sunTint[k], d * 0.14f, rain) * sunStrength;
            skyAmbient[k] = lerp(amb[k], rainAmb[k], rain) * ambTint[k] * ambStrength;
            sky[k] = lerp(zen[k], rainSky[k] * 0.72f, rain);
            sky[4 + k] = lerp(hor[k] * sunTint[k], rainSky[k], rain);
            sky[8 + k] = lerp(sunward[k] * sunTint[k], rainSky[k], rain);
            sky[12 + k] = glow[k] * sunTint[k] * (1f - 0.92f * rain);
            sunDisc[k] = day ? disc[k] * sunTint[k] * (1f - rain) * sunFade : 0f;
            cloudLight[k] = lerp(cl[k] * sunTint[k], rainSky[k] * 0.35f, rain);
            cloudAmbient[k] = lerp(ca[k], rainSky[k] * 0.85f, rain);
        }
        sky[3] = rain;
        sky[7] = golden;
        for (int k = 0; k < 3; k++) {
            // Walls facing the sun's side of the sky pick up a little of its warmth.
            skySideToward[k] = skyAmbient[k] * 0.90f + lightColor[k] * 0.045f;
            skySideAway[k] = skyAmbient[k] * 0.82f;
        }
        float ambLum = luminance(skyAmbient);
        float[] bounce = {1.05f, 0.95f, 0.70f};
        for (int k = 0; k < 3; k++) groundAmbient[k] = (ambLum * 0.55f + lightColor[k] * 0.05f) * bounce[k];

        exposure = c.exposure / 100f;
        float warmth = c.blockLightWarmth / 100f;
        blockLight[0] = 2.30f;
        blockLight[1] = 2.30f * (0.82f - 0.34f * warmth);
        blockLight[2] = 2.30f * (0.66f - 0.48f * warmth);
        minLight = 0.004f + 0.012f * gamma;
        ready = true;
    }

    private static float[] mix(float[][] keys, int i, float t) {
        return new float[]{lerp(keys[i][0], keys[i + 1][0], t), lerp(keys[i][1], keys[i + 1][1], t),
                lerp(keys[i][2], keys[i + 1][2], t)};
    }

    private static float lerp(float a, float b, float t) {
        return a + (b - a) * t;
    }

    /** smoothstep that also accepts edges in falling order. */
    private static float smooth(float e0, float e1, float x) {
        float t = Math.max(0f, Math.min(1f, (x - e0) / (e1 - e0)));
        return t * t * (3f - 2f * t);
    }

    static float luminance(float[] c) {
        return 0.2126f * c[0] + 0.7152f * c[1] + 0.0722f * c[2];
    }
}
