#version 330 core

// Aurum replacement for Sodium 0.5.13's sodium:blocks/block_layer_opaque.fsh. The vanilla branch reproduces
// Sodium's original output exactly; the Aurum branch does the lighting in include/lighting.glsl.

// Declared before the includes: the water shader reads the live (animated) block texture.
uniform sampler2D u_BlockTex;

#import <sodium:include/fog.glsl>
#import <aurum:include/terrain_uniforms.glsl>
#import <aurum:include/tonemap.glsl>
#import <aurum:include/shadow.glsl>
#import <aurum:include/sky_model.glsl>
#import <aurum:include/pbr.glsl>
#import <aurum:include/voxel_light.glsl>
#import <aurum:include/cloud_shadow.glsl>
#import <aurum:include/surface_light.glsl>
#import <aurum:include/lighting.glsl>
#import <aurum:include/water.glsl>

in vec4 v_Color;
in vec2 v_TexCoord;
in float v_FragDistance;

in float v_MaterialMipBias;
in float v_MaterialAlphaCutoff;

in vec4 v_VanillaLight;
in vec2 v_LightCoord;
in vec3 v_Position;
flat in int v_Material;

uniform vec4 u_FogColor;
uniform float u_FogStart;
uniform float u_FogEnd;

out vec4 fragColor;

void main() {
    // 3D blocks: move the texture lookup along the pack's height map (Aurum lighting only, opaque passes).
    vec2 uv = v_TexCoord;
    if (u_AurumMode == 1 && u_AurumPass == 0) uv = aurum_parallax(v_TexCoord, v_Position);
    // A modest close-range mip bias restores texel definition on solid blocks. Cutout foliage keeps Sodium's
    // filtering to avoid shimmer while it moves; parallax uses the original UV derivatives to stay stable.
    float detailBias = u_AurumMode == 1 && v_Material == 0 && dot(v_Position, v_Position) < 2304.0 ? -0.25 : 0.0;
    vec4 diffuseColor = uv == v_TexCoord ? texture(u_BlockTex, v_TexCoord, v_MaterialMipBias + detailBias)
                                         : textureGrad(u_BlockTex, uv, dFdx(v_TexCoord) * 0.84, dFdy(v_TexCoord) * 0.84);

#ifdef USE_FRAGMENT_DISCARD
    // Leaves and plants (0.8.6): their mipmaps average leaf and hole pixels to ~50 % alpha, and a 0.5 cutoff
    // turned distant crowns into see-through speckle (user's five-shader comparison: Photon and Complementary
    // keep them solid, as shader packs test alpha at ~0.1). Up close their alpha is 0 or 1, so nothing changes.
    float cutoff = (u_AurumMode == 1 && v_Material >= 1 && v_Material <= 8) ? min(v_MaterialAlphaCutoff, 0.12) : v_MaterialAlphaCutoff;
    if (diffuseColor.a < cutoff) {
        discard;
    }
    // Partly covered texels at distance are leaf colour mixed with the transparent pixels' (often dark) colour;
    // restore the leaf's own brightness.
    if (cutoff < v_MaterialAlphaCutoff) diffuseColor.rgb /= max(diffuseColor.a, 0.5);
#endif

    if (u_AurumMode == 2) {
        // Shadow pass: depth only.
        fragColor = vec4(0.0);
        return;
    }

    if (u_AurumMode == 0) {
        diffuseColor.rgb *= v_Color.rgb * v_VanillaLight.rgb;
        diffuseColor.rgb *= v_Color.a * v_VanillaLight.a;
        fragColor = _linearFog(diffuseColor, v_FragDistance, u_FogColor, u_FogStart, u_FogEnd);
        return;
    }

    if (u_AurumPass == 1) {
        // Translucent pass: water sprites get Aurum water; glass, ice and the rest keep the normal lighting.
        int id = int(textureLod(u_NormalTex, v_TexCoord, 0.0).a * 255.0 + 0.5) & 15;
        if (id == 9) {
            if (u_LightingDebug > 0) { fragColor = vec4(0.8, 0.0, 0.8, 1.0); return; }
            fragColor = vec4(aurum_shadeWater(diffuseColor, v_Color, v_LightCoord, v_Position, v_TexCoord), 1.0);
            return;
        }
    }

    vec3 lit = aurum_shadeTerrain(diffuseColor, v_Color, v_LightCoord, v_Position, v_TexCoord, uv, v_MaterialMipBias + detailBias, v_Material);
    fragColor = vec4(lit, diffuseColor.a);
}
