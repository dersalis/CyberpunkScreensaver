# Cyberpunk — development guide

- This is an independent macOS screen saver based in part on MIT-licensed Rain. Preserve LICENSE and NOTICE.md in all distributions.
- Keep host-specific ScreenSaver/AppKit code in Sources/Host and Sources/Interface; world generation and simulation must remain separate from the renderer.
- Maintain one source of truth for configuration in ExperienceSettings; validate numeric inputs before passing them to GPU.
- Do not silently change the ABI of CPU/GPU structs: verify RenderContracts.swift against Atmosphere.metal.
- Use SwiftUI and Observation for settings; guard SDK-specific APIs at runtime where required.
- Prefer deterministic tests for procedural generation and bounds checks for GPU buffers.
- Run Tests/static_checks.py locally. On macOS, additionally run Tests/test-macos.sh, build.sh and compile Metal. Never claim native tests passed if they were not run.
- Target macOS 14+ and use a sufficiently recent SDK for Liquid Glass. Verify Apple Silicon and Intel separately before release.
- Update CHANGELOG.md and docs for each meaningful architectural or user-visible change. Keep scope explicit.

## Wet-surface realism in future scenes

- Use Opustoszała ulica as the visual and technical reference when designing new scenes with wet ground. Reuse its depth-tested HDR reflection pass where a planar surface fits the scene.
- Reflect the live color, brightness and motion of lights and objects, including flickering neon, clocks and vehicle lights. Use the same lighting state for the source and its reflection.
- Distinguish materials: puddles carry sharper reflections, while rough asphalt and paving spread highlights. Use irregular puddle boundaries and preserve the underlying surface texture.
- Let precipitation control wetness and ripple strength. Use small rain-driven distortions and distance filtering to keep foreground reflections lively and distant surfaces stable.
- Verify with fixed-seed captures of dry and wet ground, and with bright and dim light sources at the same rain intensity. Keep the wet-surface pass off when the scene or weather does not need it.
