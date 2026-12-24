# Aurum

A Fabric 1.20.1 client mod with its own rendering pipeline on top of Sodium 0.5.13: golden-hour sky, warm
light, shadows, atmospheric haze, clouds and reflective water. Its performance target is 60 FPS at 1080p on an
Intel UHD 620; the current cloud environment cannot verify that target.

Current build: **0.10.1**. A new colour pipeline: the whole world is drawn in high dynamic range and one tone
curve is applied at the end, with hand-tuned sun, shade and sky colours for each time of day. See
[docs/research/GOLD_PIPELINE.md](docs/research/GOLD_PIPELINE.md).

- [Download Aurum 0.10.1](https://raw.githubusercontent.com/atobouh/aurum/main/dist/aurum-0.10.1.jar)

Older builds are in [dist/](dist/); their reports are in [docs/reports/](docs/reports/).

## Build

Needs **JDK 21** (the mod itself runs on the game's Java 17).

```powershell
./gradlew build
```

The jar lands in `build/libs/`.

Check sky integration and voxel visibility independently of Minecraft:

```bash
JAVA_HOME=/path/to/jdk21 python3 tools/check_sky_model.py
JAVA_HOME=/path/to/jdk21 python3 tools/check_voxel_lighting.py
```

## Requirements

- Minecraft 1.20.1, Fabric Loader 0.15+, Fabric API
- Sodium 0.5.x (terrain effects target 0.5.13 exactly)
- Not compatible with Iris, Oculus, Luxium or other shader/render-pipeline mods
- Recommended companion: [Custom Time Cycle](https://modrinth.com/mod/customtimecycle) for longer days

## Keys

- **F7** open settings
- **F8** toggle the GPU cost overlay

## Docs

- `docs/AURUM_SPEC.md` the build spec (binding)
- `docs/TESTING.md` what to test for the current phase and which numbers to send back
- `docs/SODIUM_NOTES.md` how Sodium's terrain shaders work and where Aurum hooks in
- `docs/DECISIONS.md` where the build differs from the spec, and why

Lighting work: [source research and diagnostic review](docs/reports/aurum-lighting-unification-research.html) — investigation and development tooling; the lighting clash is not fixed yet.
