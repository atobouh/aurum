package dev.impeccable.aurum.config;

/**
 * Look presets: variations on Aurum's own grade, moving toward the mood of a popular pack. They copy nothing from
 * those packs. Quality settings (shadows, resolution, reflections) are left alone, so a look works on every quality
 * preset. Every value stays editable afterwards.
 */
public enum LookPreset {
    /** Aurum's own look (the defaults): clear, warm sun, blue shade. */
    AURUM,
    /** Airy and soft: lower contrast and colour, more haze and glow. */
    AIRY,
    /** Clean and crisp: a little more contrast, stronger sunsets, thinner air. */
    CLEAR,
    /** Warm all day, warm shade. */
    WARM,
    /** Vivid and cool: richer colour, darker image, strong bloom and rays. */
    VIVID,
    /** Set automatically when a look value no longer matches a preset. */
    CUSTOM;

    public void applyTo(AurumConfig c) {
        if (this == CUSTOM) return;
        AurumConfig d = new AurumConfig();
        // Start from Aurum's defaults so switching looks never stacks.
        c.exposure = d.exposure;
        c.saturation = d.saturation;
        c.vibrance = d.vibrance;
        c.contrast = d.contrast;
        c.temperature = d.temperature;
        c.shadeWarmth = d.shadeWarmth;
        c.sunsetIntensity = d.sunsetIntensity;
        c.fogStrength = d.fogStrength;
        c.bloomStrength = d.bloomStrength;
        c.godRayStrength = d.godRayStrength;
        c.cloudStyle = d.cloudStyle;
        c.cloudCoverage = d.cloudCoverage;
        c.cloudShading = d.cloudShading;
        c.aoBoost = d.aoBoost;
        switch (this) {
            case AIRY -> {
                c.saturation = 92;
                c.vibrance = 104;
                c.contrast = 93;
                c.fogStrength = 160;
                c.bloomStrength = 140;
                c.godRayStrength = 130;
                c.cloudCoverage = 62;
            }
            case CLEAR -> {
                c.contrast = 106;
                c.sunsetIntensity = 140;
                c.fogStrength = 65;
                c.cloudCoverage = 42;
            }
            case WARM -> {
                c.temperature = 14;
                c.shadeWarmth = 22;
                c.sunsetIntensity = 120;
            }
            case VIVID -> {
                c.exposure = 90;
                c.saturation = 108;
                c.vibrance = 125;
                c.contrast = 108;
                c.temperature = -6;
                c.shadeWarmth = -12;
                c.sunsetIntensity = 130;
                c.bloomStrength = 150;
                c.godRayStrength = 150;
            }
            default -> { }
        }
    }
}
