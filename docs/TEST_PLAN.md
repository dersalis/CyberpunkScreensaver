# Native validation checklist

- [ ] Xcode 27.2: Debug/Release and target Cyberpunk.
- [ ] SDK 26 or newer: Swift and Metal compilation.
- [ ] CLT universal build of Cyberpunk.saver; package identifier local.ashesandtechnology.screensaver, principal class AshesExperienceView, Cyberpunk executable, licence and NOTICE.md.
- [ ] Screen saver activates and exits repeatedly, without changing upstream Rain installation.
- [ ] Legacy realms render distinct geometry, colours, vehicles and Ashfall embers.
- [ ] Studio atmosphere: selection cards, sliders, toggles, keyboard focus, VoiceOver and close action.
- [ ] PL/EN, system appearance, Liquid Glass (26+) and compatible non-glass appearance (14–15).
- [ ] Changes update the same-process preview and separate screen-saver host; restore defaults and persistence.
- [ ] Changing Reduce Motion while the preview is running disables or restores camera drift according to the saved drift preference.
- [ ] Adaptive, Efficient and Cinematic modes; weak GPU and resolution recovery.
- [ ] Apple Silicon, Intel, portrait, widescreen, multiple monitors; monitor 30 minutes and 2 hours.
- [ ] CPU tests; shader compilation and GPU validation.
- [ ] Instruments: GPU frame times, memory, power and thermal behavior.

## Neo-noir visual acceptance

- [ ] Neon Spire: monumental silhouette, amber/petrol contrast, slow air traffic and readable geometry behind wet glass.
- [ ] Searchlight proxies: tapered soft edges, no flashes, correct additive blending and no opaque occlusion artifacts.
- [ ] Ashfall: orange haze and embers.
- [ ] Opustoszała ulica defaults to rain 95%, glass condensation 35% and light intensity 90%. Verify that a saved 0.2.x scene and preferences survive the update.
- [ ] Verify on MacBook Pro M2 Pro at native resolution and low-power mode; compare frame times to 0.2.0.

## Rainy Metropolis — Stage 1 (historical)

- [ ] Fixed seed: compare the central crop between portrait, 16:9 and ultrawide captures. Buildings retain their proportions and order.
- [ ] Confirm six depth bands in geometry, the visible near/mid/far separation, distant softening, and a distinct profile for residential, office and industrial facades.
- [ ] Check that windows fade slowly across multiple minutes and that distant panes avoid high-frequency shimmer under camera drift.
- [ ] Verify neon clock readability and run the previous worlds as visual regressions.
- [ ] Measure GPU time and memory on M2 Pro at native Retina, 4K and 5K in Adaptive and Efficient, then repeat with two displays and a long soak.

### Stage 1 results

Ran the static checks, native Swift tests and universal shell build on macOS 27.2. The shader compiled and rendered on Apple M2 Pro through Metal's runtime compiler. A standalone AppKit preview loaded the signed bundle, started animation, resized twice, and stopped and restarted the view. Offline shader compilation was unavailable because the Xcode Metal Toolchain component was missing.

Reference captures use world seed `0x5241494E`, glass seed `0x5241494E ^ 0xDEADBEEF`, the preview particle budget, a fixed timestep of 1/60 s and disabled camera drift. The reference harness renders the same passes to an offscreen sRGB texture, waits for completion and saves frame 90. Generation and timing are fixed within this setup. Exact pixels can vary with GPU and driver.

| Offscreen size | GPU median | GPU p95 |
| --- | ---: | ---: |
| 1920 × 1080 | 1.07 ms | 1.54 ms |
| 810 × 1080 | 0.51 ms | 0.53 ms |
| 2560 × 1080 | 1.41 ms | 3.82 ms |

Each row uses 75 GPU command buffers after 15 warmup frames, submitted serially. The numbers cover GPU work in this preview setup. Frame presentation, steady-state FPS, power and memory usage were outside the measurement.

Intel and macOS 14/15 execution, 4K/5K and multi-display operation, configuration UI accessibility, longer window fades, sustained thermal behavior and memory measurements remain pending. Verifying a universal executable confirms the slices are present.

## Neon Streets — Stage 1

- Check the fixed 1.7 m camera, horizon and central perspective against the supplied reference.
- Compare 16:9, portrait and ultrawide captures. Geometry and vertical framing stay constant. The portrait crops the edges of the composition.
- Confirm that the asphalt, paving, gates, bridges, shutters, pipes and distant towers are static across frames.
- Validate Neon Spire and Ashfall, the previous first-slot identifiers, and the fallback for a saved Orbital Docks selection. Clock and animation of light sources have separate acceptance checks in later stages.

### Neon Streets Stage 1 results

Static checks and native Swift tests passed on macOS 27.2. The signed universal package contains arm64 and x86_64 slices. Metal compiled at runtime and rendered all three reference frames on Apple M2 Pro. Offline compiler invocation was blocked by the missing Metal Toolchain component.

The reference harness uses seed `0x53545254`, glass seed `0x53545254 ^ 0xDEADBEEF`, the preview particle budget and a fixed 1/60 s timestep. It writes frame 90 from an offscreen sRGB render target. Values below cover the last 75 serial GPU command buffers.

| Offscreen size | Median GPU | p95 GPU |
| --- | ---: | ---: |
| 1920 × 1080 | 1.12 ms | 1.79 ms |
| 810 × 1080 | 0.53 ms | 1.07 ms |
| 2560 × 1080 | 1.44 ms | 2.28 ms |

The reference captures confirm the blocked-in perspective, low horizon, asymmetric gates and a bridge framed by distant towers. The supplied reference has brighter neon, stronger pavement reflections and lower-hanging steam, which belong to subsequent stages. Intel runtime, 4K/5K, multi-display, power and thermal measurements, memory behavior and long-duration rendering remain open. GPU timings omit presentation and do not establish host FPS.

## Neon Streets — Stage 2 results

Native Swift tests verify distinct sign seeds, the five profile IDs, the shared source state between a sign and its wall spill, and unchanged geometry across aspect ratios. The Metal probe samples two seeds per profile at 60 Hz for 60 seconds. It passed on M2 Pro: stable output stayed at 1, intermittent output reached 0, and animated fixtures with different seeds had different brightness histories. The tested traces changed by less than 0.23 per sample. Run the probe separately on a Metal-capable Mac:

```sh
xcrun swiftc Tests/NeonFlickerProbe.swift -o /tmp/cyberpunk-neon-probe
/tmp/cyberpunk-neon-probe Sources/Engine/Atmosphere.metal
```

The signed universal build and AppKit preview start, resize, stop and restart passed. Metal compiled at runtime. The same seed, frame and preview capture protocol as Stage 1 produced the three Stage 2 captures.

| Offscreen size | Median GPU | p95 GPU |
| --- | ---: | ---: |
| 1920 × 1080 | 1.14 ms | 3.46 ms |
| 810 × 1080 | 0.76 ms | 0.91 ms |
| 2560 × 1080 | 1.47 ms | 2.17 ms |

Timing measures the last 75 serial GPU command buffers after a 15-frame warmup. Display presentation, persistent heat, memory and power, Intel execution, and 4K/5K host performance remain open. Wet surface reflections and their response to fixture brightness are part of Stage 3.

## Wet street verification

- Compare references with the same seed at 95% and 0% precipitation. At 0% the wet-surface pass is skipped. At 95%, gate and sign reflections appear on the road and paving.
- With precipitation still at 95%, compare high and low neon intensity. The reflection must respond to the same light state as the geometry above it.
- Inspect the road with the passing vehicle and clock active. Reflections should move with the vehicle and remain occluded by the opaque foreground.
- The smoke-test captures ran at 1920 × 1080 on Apple M2 Pro. Long-duration performance and older GPU compatibility remain open.
