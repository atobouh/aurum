package dev.impeccable.aurum.render;

import com.mojang.blaze3d.systems.RenderSystem;
import dev.impeccable.aurum.config.AurumConfig;
import dev.impeccable.aurum.director.Atmosphere;
import org.joml.Matrix4f;

/**
 * Draws Aurum's sky in place of vanilla's sky dome: one full-screen triangle, an analytic
 * gradient plus a sun disc. Vanilla keeps drawing the stars and moon afterwards.
 */
public final class SkyRenderer {
    private static final Matrix4f invViewProj = new Matrix4f();

    private SkyRenderer() {}

    /** True when Aurum draws the sky this frame (set by the frame director). */
    public static boolean active;

    /** Returns false if nothing was drawn, so the caller can fall back to vanilla. */
    public static boolean draw(Matrix4f view, Matrix4f projection) {
        ShaderProgram program = ShaderManager.get("sky/sky");
        if (!active || program == null || !Atmosphere.ready) return false;

        invViewProj.set(projection).mul(view).invert();
        AurumConfig c = AurumConfig.get();

        RenderSystem.disableBlend();
        RenderSystem.disableDepthTest();
        RenderSystem.depthMask(false);
        program.bind();
        program.setMatrix("u_InvViewProj", invViewProj);
        float[] sun = Atmosphere.sunDir;
        program.set3f("u_SunDir", sun[0], sun[1], sun[2]);
        program.set3f("u_SunDisc", Atmosphere.sunDisc[0], Atmosphere.sunDisc[1], Atmosphere.sunDisc[2]);
        program.set1f("u_SunShape", c.sunShape == dev.impeccable.aurum.config.SunShape.SQUARE ? 1f : 0f);
        program.set4fv("u_Sky[0]", Atmosphere.sky);
        GlUtil.drawFullscreenTriangle();
        ShaderProgram.unbind();
        RenderSystem.enableDepthTest();
        return true;
    }
}
