# Architecture decisions

## Rainy Metropolis — Stage 1 (historical)

- Keep realm IDs 7–9 and the existing preference record. Assign ID 10 to the new scene and activate it by default for new or reset settings.
- Cache 2.5D silhouettes in screen-height coordinates and batch opaque instanced quads far to near. Depth affects parallax, haze, saturation and window detail. A centered crop preserves scale across display proportions.
- Procedural windows live in the facade shader. Fractional coverage and fragment derivatives replace unresolved distant detail with an average. Float render targets, MPS bloom and the existing filmic composite carry light through the pane.
- Use current Metal and MPS instancing on macOS 14+ for Stage 1. GPU-driven render submission, ICBs and compute generation would add buffer ownership and synchronization without a measured submission bottleneck. Metal 4 would require another backend for the supported older systems and GPUs. Evaluate MetalFX only after collecting GPU and image-quality baselines. Temporal upscaling also needs motion vectors and a reliable history for the refractive pane.
- Keep the existing Swift language mode, SwiftUI, Observation and availability-gated Liquid Glass. Review Swift 6 actor isolation at the ScreenSaver and Metal boundaries as a separate task. Capture GPU time and command-buffer behavior with Instruments and Metal System Trace when measuring the finished scene.

## Neon Streets — Stage 1

- Replace the first slot and retain its stored raw value and shader ID. Existing choices of Neon Spire, Ashfall and Orbital Docks retain their identifiers and paths.
- The supplied reference drives the low centered vanishing point, close side walls, left and right offset archways, a transverse bridge and distant towers. All surfaces are generated procedurally. Lighting fixtures, signage, wet reflections and the facade clock follow in later stages.
- Reuse the shape pass and instance stride with one depth attachment for the street. The camera height and focal length remain constant across display shapes. Window and wall detailing is analytic, with one opaque instance batch and no independent draw per architectural feature.
- Keep shared glass precipitation and Metal/MPS on macOS 14+. A compute pass, Metal 4 or MetalFX would add a second rendering path or another pass without a demonstrated Stage 1 bottleneck. Screensaver lifecycle and Swift language mode stay as documented above.

## Neon Streets — Stage 2

- Keep architecture seeded independently of fixtures. Put the neon quad batch into the existing shape pass, read depth for occlusion, and derive bloom through the existing MPS blurs.
- Use individual stable, unstable, damaged, pulse and intermittent profiles. Non-pulse events use seeded windows and smooth ramps. A damaged face can also dim individual characters or sections. Stationary wall spill shares the fixture's seed, profile, linear colour and intensity. This approximates a local wash on the opposing surface without an additional lighting pass.
- Use cyan and magenta as the main luminous palette and reserve blue and amber for accents. The signs use original analytic strokes laid out into vertical or horizontal tiles. The existing neon intensity setting scales emitted HDR values at the source.

## Scene list update

- Show the first scene as Opustoszała ulica and retain its stored identifier. Decode the retired Orbital Docks identifier as the first scene so the other fields in the saved preferences survive.
