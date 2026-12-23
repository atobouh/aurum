# 0.10.0: one tone curve, chosen colours

Request (2026-12-23): make Aurum stunning with the best performance possible; Photon is no longer mandatory.

## Cause of the washed look

Every shader (terrain, models, sky, clouds, water, fog) applied the tone curve itself and wrote 8-bit colour. The
composite pass then undid the gamma and added fog, light shafts, bloom and grade on top of already-compressed
values. Haze turned milky, the area around the sun clipped white, and sunsets went muddy or blood red. Tuning
colours could not fix it.

## Pipeline now

1. Minecraft's main framebuffer is switched to `RGBA16F` (`PostPass.ensureHdr`). Scene, water and cloud copies
   are float too.
2. World shaders write linear radiance, gamma-encoded and unclamped (`include/tonemap.glsl`). Gamma encoding
   lets vanilla particles and other mods still blend correctly.
3. The composite decodes once, adds contact shadows, fog, shafts, clouds, bloom and flare in linear light, then
   applies the curve and grade (`include/display.glsl`), then sharpening.
4. The simulated sky table (`sky/` package) and the stack of corrections on it are gone. The sky is an analytic
   gradient; its colours, the sun, the shade and the clouds are keyframes by sun height
   (`director/Atmosphere.java`). Change the look there.
5. One distance fog fades land into the sky colour behind it. There is no separate grey band at the horizon.

The Nether, End and underwater pass through unchanged.

## What was studied

| Pack | Read for | Licence | Used |
|---|---|---|---|
| Complementary Reimagined r5.10.1 | art direction, light colours, tonemap choice | Complementary License Agreement 1.8; most code outside its grants is all rights reserved | Ideas only, no code |
| BSL 10.1.10 | sun and sky mood | restrictive | Ideas only |
| Bliss 2.1.2 (Chocapic13 base) | fog | restrictive | Ideas only |
| MakeUp Ultra Fast 9.6b | cost-saving choices | LGPL-3.0 | Ideas only |
| Photon 1.4 | optional "Punchy" curve parameters | permits modified redistribution without money; notice in `assets/aurum/licenses/` | Curve parameters |

The default curve is the published Lottes formula (GDC 2016). Public gallery screenshots of these packs were the
visual references.

## Verification

`tools/rig/` runs a dev client under Xvfb with software GL, drives it through a file bridge and saves fixed
scenes (`tools/rig/scenes.json`). Software GL shows looks faithfully but not speed.

GPU milliseconds on llvmpipe, High settings, two poses (relative only, noisy; one run before, three after):

| Pass | before | after |
|---|---|---|
| Terrain, village / lake | 69 / 127 | about 71 / 104 |
| Post (composite and effects) | 94 / 102 | about 82 / 87 |
| Clouds | 13 / 10 | about 12 to 16 / 13 to 14 |
| Effects | 13 / 16 | about 15 to 18 |

**Not measured:** the float framebuffer uses more memory bandwidth, which matters on an integrated GPU and does
not show in software GL. FPS on the Intel UHD 620 has to be checked in game.
